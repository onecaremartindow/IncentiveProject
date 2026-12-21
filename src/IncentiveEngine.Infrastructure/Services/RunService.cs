using System.Data;
using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Services;

public class RunService(IncentiveDbContext db) : IRunService
{
    public async Task<int> ExecuteAsync(int policyVersionId, int periodId, CancellationToken ct = default)
    {
        var conn = db.Database.GetDbConnection();
        var opened = false;
        try
        {
            if (conn.State != ConnectionState.Open) { await conn.OpenAsync(ct); opened = true; }

            await using var cmd = conn.CreateCommand();
            cmd.CommandText = "calc.usp_RunPolicy";
            cmd.CommandType = CommandType.StoredProcedure;

            var pv = cmd.CreateParameter(); pv.ParameterName = "@PolicyVersionId"; pv.Value = policyVersionId; cmd.Parameters.Add(pv);
            var per = cmd.CreateParameter(); per.ParameterName = "@PeriodId"; per.Value = periodId; cmd.Parameters.Add(per);
            var run = cmd.CreateParameter(); run.ParameterName = "@RunId"; run.DbType = DbType.Int32; run.Direction = ParameterDirection.Output; cmd.Parameters.Add(run);

            await cmd.ExecuteNonQueryAsync(ct);
            return run.Value is int id ? id : Convert.ToInt32(run.Value);
        }
        finally
        {
            if (opened) await conn.CloseAsync();
        }
    }

    public async Task<IReadOnlyList<RunSummaryDto>> GetRunsAsync(int take = 50, CancellationToken ct = default) =>
        await LoadSummariesAsync(null, take, ct);

    public async Task<RunResultsDto?> GetRunResultsAsync(int runId, CancellationToken ct = default)
    {
        var summary = (await LoadSummariesAsync(runId, 1, ct)).FirstOrDefault();
        if (summary is null) return null;

        var results = await (from r in db.Results
                             join e in db.Employees on r.EmployeeId equals e.EmployeeId
                             where r.RunId == runId
                             orderby r.TotalIncentive descending
                             select new { r, e.Code, e.Name }).ToListAsync(ct);

        var resultIds = results.Select(x => x.r.ResultId).ToHashSet();
        var details = await db.ResultDetails.Where(d => resultIds.Contains(d.ResultId))
            .OrderBy(d => d.DetailId).ToListAsync(ct);

        var productNames = await db.Products.ToDictionaryAsync(p => p.ProductId, p => p.Name, ct);
        var componentNames = await db.Components.ToDictionaryAsync(c => c.ComponentId, c => c.Name, ct);

        var detailsByResult = details.GroupBy(d => d.ResultId).ToDictionary(g => g.Key, g => g.Select(d =>
        {
            string? item = d.ProductId.HasValue && productNames.TryGetValue(d.ProductId.Value, out var pn) ? pn
                : d.ComponentId.HasValue && componentNames.TryGetValue(d.ComponentId.Value, out var cn) ? cn
                : null;
            return new ResultDetailDto(d.DetailId, d.LineType, item, d.MetricValue, d.SlabLabel,
                d.BaseAmount, d.MultiplierApplied, d.LineAmount, d.Notes);
        }).ToList());

        var resultDtos = results.Select(x => new ResultDto(
            x.r.ResultId, x.r.EmployeeId, x.Code, x.Name,
            x.r.IsEligible, x.r.IneligibleReason, x.r.PortfolioAchievementPct, x.r.FocusedBrandQualifier,
            x.r.QuantIncentive, x.r.QualIncentive, x.r.PerPackIncentive, x.r.BrandIncentive,
            x.r.OtherIncentive, x.r.GrossIncentive, x.r.DisqualificationAmount, x.r.SfeDeduction, x.r.PayrollDeduction, x.r.TotalIncentive,
            detailsByResult.TryGetValue(x.r.ResultId, out var dl) ? dl : new List<ResultDetailDto>())).ToList();

        var logs = await db.ExecutionLogs.Where(l => l.RunId == runId).OrderBy(l => l.LogId)
            .Select(l => new ExecutionLogDto(l.LogId, l.ResultId, l.LogLevel, l.StepCode, l.Message, l.CreatedAt))
            .ToListAsync(ct);

        return new RunResultsDto(summary, resultDtos, logs);
    }

    // Run summaries: the joined header rows, then per-run counts/payout via a GroupBy
    // (correlated aggregate subqueries don't translate cleanly, so we aggregate separately).
    private async Task<List<RunSummaryDto>> LoadSummariesAsync(int? runId, int take, CancellationToken ct)
    {
        var rows = await (from r in db.Runs
                          join co in db.Companies on r.CompanyId equals co.CompanyId
                          join pv in db.PolicyVersions on r.PolicyVersionId equals pv.PolicyVersionId
                          join pol in db.Policies on pv.PolicyId equals pol.PolicyId
                          join per in db.Periods on r.PeriodId equals per.PeriodId
                          where runId == null || r.RunId == runId
                          orderby r.RunId descending
                          select new
                          {
                              r.RunId, r.PolicyVersionId, r.PeriodId, r.CompanyId,
                              CompanyCode = co.Code, PolicyName = pol.Name, PeriodCode = per.Code,
                              r.RunBy, r.RunAt, r.Status
                          }).Take(take).ToListAsync(ct);

        var runIds = rows.Select(x => x.RunId).ToList();
        var agg = (await db.Results.Where(x => runIds.Contains(x.RunId))
                .GroupBy(x => x.RunId)
                .Select(g => new { RunId = g.Key, Count = g.Count(), Total = g.Sum(x => x.TotalIncentive) })
                .ToListAsync(ct))
            .ToDictionary(a => a.RunId);

        return rows.Select(x =>
        {
            agg.TryGetValue(x.RunId, out var a);
            return new RunSummaryDto(
                x.RunId, x.PolicyVersionId, x.PeriodId, x.CompanyId,
                x.CompanyCode, x.PolicyName, x.PeriodCode, x.RunBy, x.RunAt, x.Status,
                a?.Count ?? 0, a?.Total ?? 0m);
        }).ToList();
    }
}
