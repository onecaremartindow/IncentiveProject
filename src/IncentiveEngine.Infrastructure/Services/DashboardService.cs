using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Services;

// Builds the analytical dashboard by aggregating stored calculation results.
// "Headline" figures use the latest run per company; the trend line uses the
// latest run of every period so growth over time is visible. The dataset can be
// narrowed by company, year, policy cadence (Monthly/Quarterly), business unit,
// and a free-text employee search (see DashboardQuery).
public class DashboardService(IncentiveDbContext db) : IDashboardService
{
    public async Task<DashboardDto> GetDashboardAsync(DashboardQuery query, CancellationToken ct = default)
    {
        var companies = await db.Companies
            .Where(c => c.IsActive && (query.CompanyId == null || c.CompanyId == query.CompanyId))
            .OrderBy(c => c.Code)
            .ToListAsync(ct);

        var companyIds = companies.Select(c => c.CompanyId).ToHashSet();
        var companyCode = companies.ToDictionary(c => c.CompanyId, c => c.Code);

        DashboardDto Empty() => new(
            new DashboardKpiDto(0, 0, 0, 0, 0, 0, companies.Count),
            companies.Select(c => new CompanyPerformanceDto(c.CompanyId, c.Code, c.Name, 0, 0, 0, 0)).ToList(),
            new IncentiveCompositionDto(0, 0, 0, 0, 0),
            [], [], [], HasData: false);

        // --- Runs in scope, filtered by company / year / policy cadence ---
        var runQ =
            from r in db.Runs
            join pv in db.PolicyVersions on r.PolicyVersionId equals pv.PolicyVersionId
            join pol in db.Policies on pv.PolicyId equals pol.PolicyId
            join per in db.Periods on r.PeriodId equals per.PeriodId
            where companyIds.Contains(r.CompanyId)
            select new { Run = r, pol.Frequency, per.StartDate };

        if (query.Year is int yr)
        {
            var from = new DateOnly(yr, 1, 1);
            var to = new DateOnly(yr, 12, 31);
            runQ = runQ.Where(x => x.StartDate >= from && x.StartDate <= to);
        }
        if (!string.IsNullOrWhiteSpace(query.Frequency))
            runQ = runQ.Where(x => x.Frequency == query.Frequency);

        var runs = (await runQ.ToListAsync(ct)).Select(x => x.Run).ToList();

        // --- Employee scope: Business Unit and/or free-text search both narrow the result
        // set to matching employees. BU is taken from the employee's PrimaryBusinessUnitId
        // (the policy itself may span BUs, so employee assignment is the reliable source). ---
        List<int>? empScope = null;
        if (query.BusinessUnitId is not null || !string.IsNullOrWhiteSpace(query.EmployeeSearch))
        {
            var eq = db.Employees.Where(e => companyIds.Contains(e.CompanyId));
            if (query.BusinessUnitId is int buId)
                eq = eq.Where(e => e.PrimaryBusinessUnitId == buId);
            if (!string.IsNullOrWhiteSpace(query.EmployeeSearch))
            {
                var term = query.EmployeeSearch.Trim();
                eq = eq.Where(e => EF.Functions.Like(e.Name, $"%{term}%") || EF.Functions.Like(e.Code, $"%{term}%"));
            }
            empScope = await eq.Select(e => e.EmployeeId).ToListAsync(ct);

            // keep only runs that actually scored at least one in-scope employee
            if (empScope.Count > 0)
            {
                var allIds = runs.Select(r => r.RunId).ToList();
                var scopedRunIds = (await db.Results
                        .Where(x => allIds.Contains(x.RunId) && empScope.Contains(x.EmployeeId))
                        .Select(x => x.RunId).Distinct().ToListAsync(ct))
                    .ToHashSet();
                runs = runs.Where(r => scopedRunIds.Contains(r.RunId)).ToList();
            }
        }

        // Nothing in scope (no runs, or a BU/search that matched no one).
        if (runs.Count == 0 || (empScope is not null && empScope.Count == 0))
            return Empty();

        // Results restricted to the given runs, and (if filtering) to in-scope employees.
        IQueryable<CalculationResult> ResultsIn(IEnumerable<int> runIds)
        {
            var ids = runIds.ToList();
            var q = db.Results.Where(x => ids.Contains(x.RunId));
            if (empScope is { } ef) q = q.Where(x => ef.Contains(x.EmployeeId));
            return q;
        }

        // --- Per-run aggregates (payout, counts, avg achievement) in one grouped query ---
        var allRunIds = runs.Select(r => r.RunId).ToList();
        var perRun = (await ResultsIn(allRunIds)
                .GroupBy(x => x.RunId)
                .Select(g => new
                {
                    RunId = g.Key,
                    Payout = g.Sum(x => x.TotalIncentive),
                    Count = g.Count(),
                    Eligible = g.Count(x => x.IsEligible),
                    AvgAch = g.Average(x => (decimal?)x.PortfolioAchievementPct) // SQL AVG ignores NULLs
                })
                .ToListAsync(ct))
            .ToDictionary(x => x.RunId);

        // Latest run per company (by RunAt, then RunId).
        var latestRunByCompany = runs
            .GroupBy(r => r.CompanyId)
            .ToDictionary(
                g => g.Key,
                g => g.OrderByDescending(r => r.RunAt).ThenByDescending(r => r.RunId).First());
        var latestRunIds = latestRunByCompany.Values.Select(r => r.RunId).ToHashSet();

        // --- KPIs (across the latest run of each company) ---
        decimal totalPayout = 0;
        int empCount = 0, eligCount = 0;
        decimal achSum = 0; int achN = 0;
        foreach (var rid in latestRunIds)
        {
            if (!perRun.TryGetValue(rid, out var a)) continue;
            totalPayout += a.Payout;
            empCount += a.Count;
            eligCount += a.Eligible;
            if (a.AvgAch is decimal av) { achSum += av * a.Count; achN += a.Count; }
        }
        var kpis = new DashboardKpiDto(
            TotalPayout: totalPayout,
            EmployeeCount: empCount,
            EligibleCount: eligCount,
            EligiblePct: empCount == 0 ? 0 : Math.Round(100m * eligCount / empCount, 1),
            AvgAchievementPct: achN == 0 ? 0 : Math.Round(achSum / achN, 1),
            RunCount: runs.Count,
            CompanyCount: companies.Count);

        // --- Company-wise performance (latest run per company) ---
        var companyPerf = companies.Select(c =>
        {
            if (latestRunByCompany.TryGetValue(c.CompanyId, out var run) &&
                perRun.TryGetValue(run.RunId, out var a))
            {
                return new CompanyPerformanceDto(c.CompanyId, c.Code, c.Name,
                    a.Payout, a.Count, a.Eligible,
                    a.AvgAch is decimal av ? Math.Round(av, 1) : 0);
            }
            return new CompanyPerformanceDto(c.CompanyId, c.Code, c.Name, 0, 0, 0, 0);
        }).ToList();

        // --- Incentive composition (sum of each bucket across latest results) ---
        var comp = await ResultsIn(latestRunIds)
            .GroupBy(_ => 1)
            .Select(g => new IncentiveCompositionDto(
                g.Sum(x => x.QuantIncentive),
                g.Sum(x => x.QualIncentive),
                g.Sum(x => x.PerPackIncentive),
                g.Sum(x => x.BrandIncentive),
                g.Sum(x => x.OtherIncentive)))
            .FirstOrDefaultAsync(ct)
            ?? new IncentiveCompositionDto(0, 0, 0, 0, 0);

        // --- Growth trend: latest run of each period, ordered by period start ---
        var periodIds = runs.Select(r => r.PeriodId).Distinct().ToList();
        var periods = (await db.Periods.Where(p => periodIds.Contains(p.PeriodId)).ToListAsync(ct))
            .ToDictionary(p => p.PeriodId);

        var latestRunByCompanyPeriod = runs
            .GroupBy(r => (r.CompanyId, r.PeriodId))
            .Select(g => g.OrderByDescending(r => r.RunAt).ThenByDescending(r => r.RunId).First());

        var trend = latestRunByCompanyPeriod
            .Select(r =>
            {
                perRun.TryGetValue(r.RunId, out var a);
                periods.TryGetValue(r.PeriodId, out var p);
                return new PayoutTrendPointDto(
                    PeriodCode: p?.Code ?? $"P{r.PeriodId}",
                    PeriodName: p?.Name ?? "",
                    StartDate: p?.StartDate ?? default,
                    CompanyCode: companyCode.GetValueOrDefault(r.CompanyId, ""),
                    TotalPayout: a?.Payout ?? 0,
                    EmployeeCount: a?.Count ?? 0);
            })
            .OrderBy(t => t.StartDate).ThenBy(t => t.CompanyCode)
            .ToList();

        // --- Target vs achievement (SalesActual for each company's latest-run period) ---
        var targetAch = new List<TargetAchievementDto>();
        foreach (var c in companies)
        {
            if (!latestRunByCompany.TryGetValue(c.CompanyId, out var run)) continue;
            var salesQ =
                from sa in db.SalesActuals
                join e in db.Employees on sa.EmployeeId equals e.EmployeeId
                where sa.PeriodId == run.PeriodId && e.CompanyId == c.CompanyId
                select new { sa, e.EmployeeId };
            if (empScope is { } ef) salesQ = salesQ.Where(x => ef.Contains(x.EmployeeId));
            var agg = await salesQ
                .GroupBy(_ => 1)
                .Select(g => new { Target = g.Sum(x => x.sa.TargetValue), Actual = g.Sum(x => x.sa.ActualValue) })
                .FirstOrDefaultAsync(ct);
            if (agg is null || agg.Target == 0 && agg.Actual == 0) continue;
            targetAch.Add(new TargetAchievementDto(
                c.CompanyId, c.Code, agg.Target, agg.Actual,
                agg.Target == 0 ? 0 : Math.Round(100m * agg.Actual / agg.Target, 1)));
        }

        // --- Top earners (across latest results) ---
        var topRaw = await (
            from x in ResultsIn(latestRunIds)
            join e in db.Employees on x.EmployeeId equals e.EmployeeId
            orderby x.TotalIncentive descending
            select new { e.Code, e.Name, e.CompanyId, x.TotalIncentive, x.IsEligible })
            .Take(10)
            .ToListAsync(ct);
        var topEmployees = topRaw.Select(t => new TopEmployeeDto(
            t.Code, t.Name, companyCode.GetValueOrDefault(t.CompanyId, ""),
            t.TotalIncentive, t.IsEligible)).ToList();

        return new DashboardDto(kpis, companyPerf, comp, trend, targetAch, topEmployees, HasData: true);
    }

    // --- Filter dropdown values, dependent on the selected company ---
    public async Task<DashboardFilterOptionsDto> GetFilterOptionsAsync(int? companyId, CancellationToken ct = default)
    {
        // Years and cadences are taken from periods/policies that actually have runs, so
        // the dropdowns never offer a value that would show an empty dashboard.
        var runCtx = await (
            from r in db.Runs
            join pv in db.PolicyVersions on r.PolicyVersionId equals pv.PolicyVersionId
            join pol in db.Policies on pv.PolicyId equals pol.PolicyId
            join per in db.Periods on r.PeriodId equals per.PeriodId
            where companyId == null || r.CompanyId == companyId
            select new { per.StartDate, pol.Frequency })
            .ToListAsync(ct);

        var years = runCtx.Select(x => x.StartDate.Year).Distinct().OrderByDescending(y => y).ToList();
        var freqs = runCtx.Select(x => x.Frequency).Where(f => !string.IsNullOrEmpty(f))
                          .Distinct().OrderBy(f => f).ToList();

        // Business units depend on the company selection (all BUs of the scoped company/ies).
        var bus = await db.BusinessUnits
            .Where(b => companyId == null || b.CompanyId == companyId)
            .OrderBy(b => b.CompanyId).ThenBy(b => b.Code)
            .Select(b => new BusinessUnitDto(b.BusinessUnitId, b.CompanyId, b.Code, b.Name))
            .ToListAsync(ct);

        return new DashboardFilterOptionsDto(years, freqs, bus);
    }
}
