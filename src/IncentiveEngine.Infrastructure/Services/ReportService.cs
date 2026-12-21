using System.Text.Json;
using ClosedXML.Excel;
using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace IncentiveEngine.Infrastructure.Services;

// Reconstructs the BH-style quarterly incentive report from the stored run
// (calc.CalculationResult + calc.SalesActual) and renders it to Excel and PDF.
public class ReportService(IncentiveDbContext db) : IReportService
{
    static ReportService() => QuestPDF.Settings.License = LicenseType.Community;

    private const string MoneyFmt = "#,##0";
    private const string PctFmt = "0.0\"%\"";

    // ---------------------------------------------------------------- build ----
    public async Task<QuarterlyReportDto?> BuildAsync(int runId, CancellationToken ct = default)
    {
        var run = await db.Runs.FirstOrDefaultAsync(r => r.RunId == runId, ct);
        if (run is null) return null;

        var company = await db.Companies.FirstOrDefaultAsync(c => c.CompanyId == run.CompanyId, ct);
        var period = await db.Periods.FirstOrDefaultAsync(p => p.PeriodId == run.PeriodId, ct);
        var pv = await db.PolicyVersions.FirstOrDefaultAsync(v => v.PolicyVersionId == run.PolicyVersionId, ct);
        var policy = pv is null ? null : await db.Policies.FirstOrDefaultAsync(p => p.PolicyId == pv.PolicyId, ct);

        // quant thresholds per role group (brandThreshold / requireObservation / obThreshold)
        var quantComps = await db.Components
            .Where(c => c.PolicyVersionId == run.PolicyVersionId && c.ComponentType == "FixedAmountValueSlab")
            .ToListAsync(ct);
        var thresh = new Dictionary<int, (decimal brand, bool reqOb, decimal ob)>();
        foreach (var c in quantComps.Where(c => c.RoleGroupId.HasValue))
            thresh[c.RoleGroupId!.Value] = ParseThreshold(c.ParamsJson);

        var roles = await db.Roles.ToDictionaryAsync(r => r.RoleId, ct);

        var results = await (from r in db.Results
                             join e in db.Employees on r.EmployeeId equals e.EmployeeId
                             where r.RunId == runId
                             orderby e.EmployeeId
                             select new { r, e.EmployeeId, e.Code, e.Name, e.RoleId }).ToListAsync(ct);

        var empIds = results.Select(x => x.EmployeeId).ToHashSet();
        var sales = await db.SalesActuals
            .Where(s => s.PeriodId == run.PeriodId && empIds.Contains(s.EmployeeId)).ToListAsync(ct);
        var products = await db.Products.ToDictionaryAsync(p => p.ProductId, ct);
        var families = await db.BrandFamilies.ToDictionaryAsync(f => f.BrandFamilyId, ct);

        // focused brand families that actually appear in this run (ordered) -> column blocks
        var focusFamIds = sales
            .Select(s => products.GetValueOrDefault(s.ProductId))
            .Where(p => p is { BrandFamilyId: not null } &&
                        families.TryGetValue(p.BrandFamilyId!.Value, out var f) && f.IsFocused)
            .Select(p => p!.BrandFamilyId!.Value)
            .Distinct().OrderBy(x => x).ToList();
        var brandCols = focusFamIds.Select(id => new ReportBrandColumn(id, families[id].Code, families[id].Name)).ToList();

        var salesByEmp = sales.GroupBy(s => s.EmployeeId).ToDictionary(g => g.Key, g => g.ToList());

        var rows = new List<ReportRow>();
        int sno = 0;
        foreach (var x in results)
        {
            sno++;
            var es = salesByEmp.GetValueOrDefault(x.EmployeeId) ?? new List<SalesActual>();
            var roleGroupId = roles.TryGetValue(x.RoleId, out var rl) ? rl.RoleGroupId : 0;
            var desg = rl?.Code ?? "";
            var th = thresh.TryGetValue(roleGroupId, out var t) ? t : (95m, false, 0m);

            // total portfolio = all non-new products
            decimal pTgt = 0, pSal = 0;
            foreach (var s in es)
                if (products.TryGetValue(s.ProductId, out var p) && !p.IsNewLaunch)
                { pTgt += s.TargetValue; pSal += s.ActualValue; }
            decimal? pAch = x.r.PortfolioAchievementPct ?? (pTgt > 0 ? Math.Round(100m * pSal / pTgt, 2) : null);

            var cells = new List<ReportBrandCell>();
            foreach (var famId in focusFamIds)
            {
                var fr = es.Where(s => products.TryGetValue(s.ProductId, out var p) && p.BrandFamilyId == famId).ToList();
                if (fr.Count == 0) { cells.Add(new ReportBrandCell(null, null, null, null, null, null, false)); continue; }
                decimal tgt = fr.Sum(s => s.TargetValue), sal = fr.Sum(s => s.ActualValue);
                decimal obT = fr.Sum(s => s.PrevQtrAvgMonthlyValue ?? 0), obS = fr.Sum(s => s.FollowUpMonthValue ?? 0);
                decimal? ach = tgt > 0 ? 100m * sal / tgt : null;
                decimal? obAch = obT > 0 ? 100m * obS / obT : null;
                bool qualifies = ach is not null && ach >= th.Item1
                                 && (!th.Item2 || (obAch is not null && obAch >= th.Item3));
                cells.Add(new ReportBrandCell(tgt, sal, ach, obT == 0 ? null : obT, obS == 0 ? null : obS, obAch, qualifies));
            }

            int fbCount = x.r.FocusedBrandQualifier switch
            { "ALL_THREE" => 3, "TWO" => 2, "ONE" => 1, _ => 0 };

            rows.Add(new ReportRow(sno, desg, x.Code, x.Name, x.r.IsEligible, x.r.IneligibleReason,
                pTgt == 0 ? null : pTgt, pSal == 0 ? null : pSal, pAch,
                fbCount, x.r.FocusedBrandQualifier,
                cells, x.r.QuantIncentive, x.r.QualIncentive, x.r.TotalIncentive));
        }

        return new QuarterlyReportDto(
            runId, company?.Code ?? "", policy?.Name ?? "", pv?.VersionNo ?? 0,
            period?.Code ?? "", period?.Name ?? "", run.RunAt, run.RunBy,
            brandCols, rows,
            rows.Sum(r => r.QuantIncentive), rows.Sum(r => r.QualIncentive),
            rows.Sum(r => r.TotalIncentive), rows.Count);
    }

    // ------------------------------------------------------- UCC (qualitative) ----
    // Reconstructs the "Qualitative (UCC GOLM/GOLQ)" sheet from the raw chemist counts
    // (calc.UccMonthly + calc.UccPriorQuarter). Returns null when the run's period has no
    // UCC data (so only MDL quarterly runs get the extra sheet).
    private const decimal GolqThresholdPct = 14.5m;

    public async Task<UccReportDto?> BuildUccAsync(int runId, CancellationToken ct = default)
    {
        var run = await db.Runs.FirstOrDefaultAsync(r => r.RunId == runId, ct);
        if (run is null) return null;

        var monthly = await db.UccMonthly.Where(u => u.PeriodId == run.PeriodId).ToListAsync(ct);
        if (monthly.Count == 0) return null;  // nothing to show for this run
        var prior = await db.UccPriorQuarter.Where(u => u.PeriodId == run.PeriodId).ToListAsync(ct);

        var families = await db.BrandFamilies.ToDictionaryAsync(f => f.BrandFamilyId, ct);
        var roles = await db.Roles.ToDictionaryAsync(r => r.RoleId, ct);

        // global month order: lead-in month(s) (InQuarter=0) first, then in-quarter months
        var months = monthly.Select(m => (m.MonthStart, m.InQuarter)).Distinct()
            .OrderBy(m => m.InQuarter ? 1 : 0).ThenBy(m => m.MonthStart).ToList();
        int leadIn = months.Count(m => !m.InQuarter);
        var monthLabels = months.Select(m => $"{m.MonthStart:MMM}'{m.MonthStart:yy}").ToList();

        // focus brands that actually have UCC data, in a stable block order
        var brandIds = monthly.Select(m => m.BrandFamilyId).Distinct().OrderBy(x => x).ToList();
        var brandCols = brandIds.Select(id => new ReportBrandColumn(
            id, families.GetValueOrDefault(id)?.Code ?? id.ToString(),
            families.GetValueOrDefault(id)?.Name ?? "")).ToList();

        // index the counts: (employee, brand, monthStart) -> count ; (employee,brand) -> prevQtr
        var cnt = monthly.GroupBy(m => (m.EmployeeId, m.BrandFamilyId))
            .ToDictionary(g => g.Key, g => g.ToDictionary(x => x.MonthStart, x => x.UccCount));
        var prev = prior.GroupBy(p => (p.EmployeeId, p.BrandFamilyId))
            .ToDictionary(g => g.Key, g => g.First().PrevQtrUccTotal);

        var results = await (from r in db.Results
                             join e in db.Employees on r.EmployeeId equals e.EmployeeId
                             where r.RunId == runId
                             orderby e.EmployeeId
                             select new { r, e.EmployeeId, e.Code, e.Name, e.RoleId }).ToListAsync(ct);

        var empIds = results.Select(x => x.EmployeeId).ToHashSet();
        var sales = await db.SalesActuals
            .Where(s => s.PeriodId == run.PeriodId && empIds.Contains(s.EmployeeId)).ToListAsync(ct);
        var products = await db.Products.ToDictionaryAsync(p => p.ProductId, ct);
        var salesByEmp = sales.GroupBy(s => s.EmployeeId).ToDictionary(g => g.Key, g => g.ToList());

        var rows = new List<UccRow>();
        int sno = 0;
        foreach (var x in results)
        {
            sno++;
            var desg = roles.TryGetValue(x.RoleId, out var rl) ? rl.Code : "";

            // total portfolio = all non-new products (same basis as the quant sheet)
            decimal pTgt = 0, pSal = 0;
            foreach (var s in salesByEmp.GetValueOrDefault(x.EmployeeId) ?? new())
                if (products.TryGetValue(s.ProductId, out var p) && !p.IsNewLaunch)
                { pTgt += s.TargetValue; pSal += s.ActualValue; }
            decimal? pAch = x.r.PortfolioAchievementPct ?? (pTgt > 0 ? Math.Round(100m * pSal / pTgt, 2) : null);

            var blocks = new List<UccBrandBlock>();
            int golqAch = 0;
            foreach (var bId in brandIds)
            {
                cnt.TryGetValue((x.EmployeeId, bId), out var byMonth);
                var counts = new List<int?>();
                foreach (var (ms, _) in months)
                    counts.Add(byMonth != null && byMonth.TryGetValue(ms, out var c) ? c : (int?)null);

                var golm = new List<decimal?>();
                for (int i = 0; i < counts.Count; i++)
                {
                    if (i < leadIn || i == 0 || counts[i] is null || counts[i - 1] is null || counts[i - 1] == 0)
                        golm.Add(null);
                    else
                        golm.Add(Math.Round(100m * ((decimal)counts[i]!.Value / counts[i - 1]!.Value - 1m), 2));
                }

                int? prevQ = prev.TryGetValue((x.EmployeeId, bId), out var pq) ? pq : (int?)null;
                int? currQ = counts.Skip(leadIn).Any(v => v.HasValue)
                    ? counts.Skip(leadIn).Sum(v => v ?? 0) : (int?)null;
                decimal? golq = (prevQ is > 0 && currQ is not null)
                    ? Math.Round(100m * ((decimal)currQ.Value / prevQ.Value - 1m), 2) : null;

                var inQGolm = golm.Skip(leadIn).ToList();
                int posMonths = inQGolm.Count(g => g is > 0);
                bool qualifies = inQGolm.Count > 0 && posMonths == inQGolm.Count
                                 && golq is not null && golq >= GolqThresholdPct;
                if (qualifies) golqAch++;

                blocks.Add(new UccBrandBlock(bId, brandCols.First(b => b.BrandFamilyId == bId).Code,
                    families.GetValueOrDefault(bId)?.Name ?? "", counts, golm, prevQ, currQ, golq,
                    posMonths, qualifies));
            }

            rows.Add(new UccRow(sno, desg, x.Code, x.Name, x.r.IsEligible,
                pTgt == 0 ? null : pTgt, pSal == 0 ? null : pSal, pAch,
                blocks, golqAch, x.r.QualIncentive));
        }

        return new UccReportDto(brandCols, monthLabels, leadIn, GolqThresholdPct, rows);
    }

    private static (decimal, bool, decimal) ParseThreshold(string? json)
    {
        decimal brand = 95m, ob = 0m; bool reqOb = false;
        if (!string.IsNullOrWhiteSpace(json))
        {
            try
            {
                using var d = JsonDocument.Parse(json);
                var root = d.RootElement;
                if (root.TryGetProperty("brandThreshold", out var b) && b.TryGetDecimal(out var bv)) brand = bv;
                if (root.TryGetProperty("obThreshold", out var o) && o.TryGetDecimal(out var ov)) ob = ov;
                if (root.TryGetProperty("requireObservation", out var r))
                    reqOb = r.ValueKind == JsonValueKind.Number ? r.GetInt32() == 1
                          : r.ValueKind is JsonValueKind.True;
            }
            catch { /* defaults */ }
        }
        return (brand, reqOb, ob);
    }

    // ---------------------------------------------------------------- excel ----
    public async Task<ReportFile?> GenerateExcelAsync(int runId, CancellationToken ct = default)
    {
        var rpt = await BuildAsync(runId, ct);
        if (rpt is null) return null;

        using var wb = new XLWorkbook();
        var ws = wb.AddWorksheet("Quarterly Incentive");
        int nb = rpt.Brands.Count;

        // ---- title block ----
        ws.Cell(1, 1).Value = $"{rpt.CompanyCode} — {rpt.PolicyName} (v{rpt.VersionNo})";
        ws.Cell(1, 1).Style.Font.SetBold().Font.SetFontSize(14);
        ws.Cell(2, 1).Value = $"Period: {rpt.PeriodCode} — {rpt.PeriodName}   |   Run #{rpt.RunId} by {rpt.RunBy} on {rpt.RunAt:yyyy-MM-dd HH:mm} UTC";
        ws.Cell(3, 1).Value = $"Employees: {rpt.EmployeeCount}   |   Quantitative: {rpt.TotalQuant:#,##0}   |   Qualitative: {rpt.TotalQual:#,##0}   |   Total payout: PKR {rpt.TotalPayout:#,##0}";
        ws.Cell(3, 1).Style.Font.SetBold();

        const int hr1 = 5, hr2 = 6, dataStart = 7;
        int resBase = 8 + 7 * nb;                 // first of the 5 incentive/result cols
        int lastCol = resBase + 4;

        // ---- group header (row 5) ----
        void Group(int c1, int c2, string text, string color)
        {
            var rng = ws.Range(hr1, c1, hr1, c2);
            if (c2 > c1) rng.Merge();
            rng.Value = text;
            rng.Style.Font.SetBold().Font.FontColor = XLColor.White;
            rng.Style.Fill.BackgroundColor = XLColor.FromHtml(color);
            rng.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            rng.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
        }
        Group(1, 4, "EMPLOYEE", "#334155");
        Group(5, 7, "TOTAL PORTFOLIO", "#0f766e");
        for (int i = 0; i < nb; i++)
        {
            int c = 8 + 7 * i;
            Group(c, c + 6, rpt.Brands[i].Name.Replace("\n", " "), (i % 2 == 0) ? "#1d4ed8" : "#6d28d9");
        }
        Group(resBase, lastCol, "INCENTIVE (PKR)", "#b45309");

        // ---- sub header (row 6) ----
        string[] baseHdr = { "Sno", "Desg.", "Emp Code", "Name", "Target", "Sales", "Ach%" };
        for (int i = 0; i < baseHdr.Length; i++) ws.Cell(hr2, i + 1).Value = baseHdr[i];
        string[] brandHdr = { "Target", "Sales", "Ach%", "OB Target", "OB Apr Sales", "OB Ach%", "Qual" };
        for (int i = 0; i < nb; i++)
            for (int j = 0; j < brandHdr.Length; j++)
                ws.Cell(hr2, 8 + 7 * i + j).Value = brandHdr[j];
        string[] resHdr = { "FB Ach Count", "Tier", "Quantitative", "Qualitative", "Total" };
        for (int j = 0; j < resHdr.Length; j++) ws.Cell(hr2, resBase + j).Value = resHdr[j];

        var sub = ws.Range(hr2, 1, hr2, lastCol);
        sub.Style.Font.SetBold();
        sub.Style.Fill.BackgroundColor = XLColor.FromHtml("#e2e8f0");
        sub.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
        sub.Style.Alignment.WrapText = true;

        // ---- data ----
        int row = dataStart;
        foreach (var r in rpt.Rows)
        {
            int c = 1;
            ws.Cell(row, c++).Value = r.Sno;
            ws.Cell(row, c++).Value = r.Desg;
            ws.Cell(row, c++).Value = r.EmpCode;
            ws.Cell(row, c++).Value = r.Name;
            Money(ws.Cell(row, c++), r.PortfolioTarget);
            Money(ws.Cell(row, c++), r.PortfolioSales);
            Pct(ws.Cell(row, c++), r.PortfolioAchPct);
            foreach (var b in r.Brands)
            {
                Money(ws.Cell(row, c++), b.Target);
                Money(ws.Cell(row, c++), b.Sales);
                Pct(ws.Cell(row, c++), b.AchPct);
                Money(ws.Cell(row, c++), b.ObTarget);
                Money(ws.Cell(row, c++), b.ObSales);
                Pct(ws.Cell(row, c++), b.ObAchPct);
                var q = ws.Cell(row, c++);
                q.Value = b.Qualifies ? "✓" : "";
                q.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                if (b.Qualifies) q.Style.Font.FontColor = XLColor.FromHtml("#15803d");
            }
            ws.Cell(row, c++).Value = r.FocusBrandAchCount;
            ws.Cell(row, c++).Value = r.Tier ?? "";
            Money(ws.Cell(row, c++), r.QuantIncentive == 0 ? null : r.QuantIncentive);
            Money(ws.Cell(row, c++), r.QualIncentive == 0 ? null : r.QualIncentive);
            var tot = ws.Cell(row, c++);
            Money(tot, r.TotalIncentive); tot.Style.Font.SetBold();

            if (!r.IsEligible)
            {
                ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = XLColor.FromHtml("#fef2f2");
                if (!string.IsNullOrEmpty(r.IneligibleReason)) ws.Cell(row, 4).GetComment().AddText(r.IneligibleReason);
            }
            row++;
        }

        // ---- totals ----
        var totLabel = ws.Range(row, 1, row, resBase - 1);
        totLabel.Merge().Value = "TOTAL";
        totLabel.Style.Font.SetBold();
        totLabel.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
        Money(ws.Cell(row, resBase + 2), rpt.TotalQuant);
        Money(ws.Cell(row, resBase + 3), rpt.TotalQual);
        Money(ws.Cell(row, resBase + 4), rpt.TotalPayout);
        ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = XLColor.FromHtml("#fde68a");
        ws.Range(row, resBase, row, lastCol).Style.Font.SetBold();

        // ---- frame ----
        var all = ws.Range(hr1, 1, row, lastCol);
        all.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
        all.Style.Border.InsideBorder = XLBorderStyleValues.Hair;
        all.Style.Border.OutsideBorderColor = XLColor.FromHtml("#cbd5e1");
        all.Style.Border.InsideBorderColor = XLColor.FromHtml("#cbd5e1");
        ws.Range(dataStart, 1, row - 1, lastCol).SetAutoFilter();
        ws.SheetView.Freeze(dataStart - 1, 4);
        ws.Columns(1, lastCol).AdjustToContents(hr2, row, 6, 26);
        ws.Column(4).Width = Math.Max(ws.Column(4).Width, 22); // Name

        // ---- qualitative UCC GOLM/GOLQ sheet (only when the run's period has UCC data) ----
        var ucc = await BuildUccAsync(runId, ct);
        if (ucc is not null) BuildUccSheet(wb, rpt, ucc);

        using var ms = new MemoryStream();
        wb.SaveAs(ms);
        return new ReportFile(ms.ToArray(), FileName(rpt, "xlsx"),
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
    }

    private static void Money(IXLCell cell, decimal? v)
    {
        if (v is null) { cell.Value = ""; return; }
        cell.Value = Math.Round(v.Value, 0);
        cell.Style.NumberFormat.Format = MoneyFmt;
    }
    private static void Pct(IXLCell cell, decimal? v)
    {
        if (v is null) { cell.Value = ""; return; }
        cell.Value = v.Value;
        cell.Style.NumberFormat.Format = PctFmt;
    }

    // ---------------------------------------------------- UCC GOLM/GOLQ sheet ----
    // Renders the "Qualitative (UCC GOLM/GOLQ 15%)" layout: per employee, per focus brand,
    // the monthly chemist counts + month-over-month GOLM% + quarter-over-quarter GOLQ%,
    // the count of brands clearing the GOLQ threshold, and the qualitative amount payable.
    private static void BuildUccSheet(XLWorkbook wb, QuarterlyReportDto rpt, UccReportDto ucc)
    {
        var ws = wb.AddWorksheet("Qualitative (UCC GOLM-GOLQ)");
        int nb = ucc.Brands.Count;
        int nm = ucc.MonthLabels.Count;        // total months (lead-in + in-quarter)
        int inQ = nm - ucc.LeadInCount;         // in-quarter months (GOLM columns)
        int blockW = nm + inQ + 5;              // counts + GOLM + (PrevQ,CurrQ,GOLQ,+GOLM,Qual)

        // ---- title block ----
        ws.Cell(1, 1).Value = $"{rpt.CompanyCode} — {rpt.PolicyName} (v{rpt.VersionNo}) — Qualitative UCC GOLM / GOLQ";
        ws.Cell(1, 1).Style.Font.SetBold().Font.SetFontSize(14);
        ws.Cell(2, 1).Value = $"Period: {rpt.PeriodCode} — {rpt.PeriodName}   |   Run #{rpt.RunId}   |   GOLQ qualify threshold: {ucc.GolqThresholdPct:0.#}%   |   GOLM gate: positive every in-quarter month";
        ws.Cell(3, 1).Value = $"A focus brand counts toward the qualitative tier when its UCC grows every in-quarter month (GOLM > 0) AND the quarter beats the prior quarter by ≥ {ucc.GolqThresholdPct:0.#}% (GOLQ).";
        ws.Cell(3, 1).Style.Font.SetItalic().Font.FontColor = XLColor.FromHtml("#64748b");

        const int hr1 = 5, hr2 = 6, dataStart = 7;
        int fixedCols = 8;                      // Sno,Desg,EmpCode,Name,PortTgt,PortSales,PortAch%,GOLQ Ach Count
        int brandBase = fixedCols + 1;          // first brand-block column
        int lastCol = fixedCols + nb * blockW + 1;   // +1 for the Qualitative payable column

        void Group(int c1, int c2, string text, string color)
        {
            var rng = ws.Range(hr1, c1, hr1, c2);
            if (c2 > c1) rng.Merge();
            rng.Value = text;
            rng.Style.Font.SetBold().Font.FontColor = XLColor.White;
            rng.Style.Fill.BackgroundColor = XLColor.FromHtml(color);
            rng.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
            rng.Style.Alignment.Vertical = XLAlignmentVerticalValues.Center;
            rng.Style.Alignment.WrapText = true;
        }
        Group(1, 4, "EMPLOYEE", "#334155");
        Group(5, 7, "TOTAL PORTFOLIO", "#0f766e");
        Group(8, 8, "GOLQ Ach Count", "#7c2d12");
        for (int i = 0; i < nb; i++)
        {
            int c = brandBase + i * blockW;
            Group(c, c + blockW - 1, ucc.Brands[i].Name.Replace("\n", " ") + " — Unique Chemist Count",
                  (i % 2 == 0) ? "#1d4ed8" : "#6d28d9");
        }
        Group(lastCol, lastCol, "Qualitative Incentive Payable", "#b45309");

        // ---- sub header ----
        string[] baseHdr = { "Sno", "Desg.", "Emp Code", "Name", "Target", "Sales", "Ach%", "Count" };
        for (int i = 0; i < baseHdr.Length; i++) ws.Cell(hr2, i + 1).Value = baseHdr[i];
        for (int i = 0; i < nb; i++)
        {
            int c = brandBase + i * blockW;
            foreach (var lbl in ucc.MonthLabels) ws.Cell(hr2, c++).Value = lbl;                 // monthly counts
            for (int m = ucc.LeadInCount; m < nm; m++) ws.Cell(hr2, c++).Value = $"GOLM {ucc.MonthLabels[m]}"; // GOLM per in-quarter month
            ws.Cell(hr2, c++).Value = "Prev Qtr";
            ws.Cell(hr2, c++).Value = "Curr Qtr";
            ws.Cell(hr2, c++).Value = "GOLQ%";
            ws.Cell(hr2, c++).Value = "+GOLM Mths";
            ws.Cell(hr2, c++).Value = "Qual";
        }
        ws.Cell(hr2, lastCol).Value = "PKR";

        var sub = ws.Range(hr2, 1, hr2, lastCol);
        sub.Style.Font.SetBold();
        sub.Style.Fill.BackgroundColor = XLColor.FromHtml("#e2e8f0");
        sub.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
        sub.Style.Alignment.WrapText = true;

        // ---- data ----
        int row = dataStart;
        foreach (var r in ucc.Rows)
        {
            int c = 1;
            ws.Cell(row, c++).Value = r.Sno;
            ws.Cell(row, c++).Value = r.Desg;
            ws.Cell(row, c++).Value = r.EmpCode;
            ws.Cell(row, c++).Value = r.Name;
            Money(ws.Cell(row, c++), r.PortfolioTarget);
            Money(ws.Cell(row, c++), r.PortfolioSales);
            Pct(ws.Cell(row, c++), r.PortfolioAchPct);
            var gc = ws.Cell(row, c++); gc.Value = r.GolqAchCount;
            gc.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;

            foreach (var b in r.Brands)
            {
                foreach (var cnt in b.Counts)
                {
                    var cell = ws.Cell(row, c++);
                    if (cnt is null) cell.Value = "";
                    else { cell.Value = cnt.Value; cell.Style.NumberFormat.Format = "#,##0"; }
                    cell.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                }
                for (int m = ucc.LeadInCount; m < nm; m++) GolmCell(ws.Cell(row, c++), b.GolmPct[m]);
                IntCell(ws.Cell(row, c++), b.PrevQtrUcc);
                IntCell(ws.Cell(row, c++), b.CurrQtrUcc);
                GolmCell(ws.Cell(row, c++), b.GolqPct, ucc.GolqThresholdPct);
                var pm = ws.Cell(row, c++); pm.Value = b.PositiveGolmMonths;
                pm.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                var q = ws.Cell(row, c++);
                q.Value = b.Qualifies ? "✓" : "";
                q.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
                if (b.Qualifies) q.Style.Font.SetBold().Font.FontColor = XLColor.FromHtml("#15803d");
            }
            var pay = ws.Cell(row, lastCol);
            Money(pay, r.QualIncentive == 0 ? null : r.QualIncentive);
            pay.Style.Font.SetBold();

            if (!r.IsEligible)
                ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = XLColor.FromHtml("#fef2f2");
            row++;
        }

        // ---- totals ----
        var totLabel = ws.Range(row, 1, row, lastCol - 1);
        totLabel.Merge().Value = "TOTAL  (qualitative payout)";
        totLabel.Style.Font.SetBold();
        totLabel.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Right;
        var totVal = ws.Cell(row, lastCol);
        Money(totVal, ucc.Rows.Sum(x => x.QualIncentive)); totVal.Style.Font.SetBold();
        ws.Range(row, 1, row, lastCol).Style.Fill.BackgroundColor = XLColor.FromHtml("#fde68a");

        // ---- frame ----
        var all = ws.Range(hr1, 1, row, lastCol);
        all.Style.Border.OutsideBorder = XLBorderStyleValues.Thin;
        all.Style.Border.InsideBorder = XLBorderStyleValues.Hair;
        all.Style.Border.OutsideBorderColor = XLColor.FromHtml("#cbd5e1");
        all.Style.Border.InsideBorderColor = XLColor.FromHtml("#cbd5e1");
        ws.Range(dataStart, 1, row - 1, lastCol).SetAutoFilter();
        ws.SheetView.Freeze(dataStart - 1, 4);
        ws.Columns(1, lastCol).AdjustToContents(hr2, row, 5, 20);
        ws.Column(4).Width = Math.Max(ws.Column(4).Width, 22); // Name
    }

    private static void IntCell(IXLCell cell, int? v)
    {
        cell.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
        if (v is null) { cell.Value = ""; return; }
        cell.Value = v.Value;
        cell.Style.NumberFormat.Format = "#,##0";
    }

    // GOLM/GOLQ growth %: values are already ×100 (e.g. 12.03 = +12.03%). Green when it
    // clears an optional threshold (GOLQ), red when negative.
    private static void GolmCell(IXLCell cell, decimal? v, decimal? greenAt = null)
    {
        cell.Style.Alignment.Horizontal = XLAlignmentHorizontalValues.Center;
        if (v is null) { cell.Value = ""; return; }
        cell.Value = v.Value / 100m;
        cell.Style.NumberFormat.Format = "0.0%";
        if (greenAt is not null && v >= greenAt) cell.Style.Font.SetBold().Font.FontColor = XLColor.FromHtml("#15803d");
        else if (v < 0) cell.Style.Font.FontColor = XLColor.FromHtml("#b91c1c");
    }

    // ------------------------------------------------------------------ pdf ----
    public async Task<ReportFile?> GeneratePdfAsync(int runId, CancellationToken ct = default)
    {
        var rpt = await BuildAsync(runId, ct);
        if (rpt is null) return null;

        var bytes = Document.Create(doc =>
        {
            doc.Page(page =>
            {
                page.Size(PageSizes.A4.Landscape());
                page.Margin(16);
                page.DefaultTextStyle(x => x.FontSize(7));

                page.Header().Column(col =>
                {
                    col.Item().Text($"{rpt.CompanyCode} — {rpt.PolicyName} (v{rpt.VersionNo})")
                        .FontSize(13).Bold();
                    col.Item().Text($"Period {rpt.PeriodCode} — {rpt.PeriodName}   •   Run #{rpt.RunId} by {rpt.RunBy} on {rpt.RunAt:yyyy-MM-dd HH:mm} UTC")
                        .FontSize(8).FontColor(Colors.Grey.Darken1);
                    col.Item().PaddingTop(2).Text(
                        $"Employees {rpt.EmployeeCount}   •   Quantitative {rpt.TotalQuant:#,##0}   •   Qualitative {rpt.TotalQual:#,##0}   •   Total payout PKR {rpt.TotalPayout:#,##0}")
                        .FontSize(8).Bold();
                    col.Item().PaddingTop(4).LineHorizontal(0.75f).LineColor(Colors.Grey.Medium);
                });

                page.Content().PaddingTop(4).Table(table =>
                {
                    table.ColumnsDefinition(c =>
                    {
                        c.ConstantColumn(20); // Sno
                        c.ConstantColumn(34); // Desg
                        c.RelativeColumn(2.6f); // Name
                        c.RelativeColumn(1.1f); // Port Tgt
                        c.RelativeColumn(1.1f); // Port Sales
                        c.ConstantColumn(34); // Port %
                        foreach (var _ in rpt.Brands) { c.ConstantColumn(34); c.ConstantColumn(34); } // Ach% / OB%
                        c.ConstantColumn(26); // FB count
                        c.RelativeColumn(1.1f); // Quant
                        c.RelativeColumn(1.1f); // Qual
                        c.RelativeColumn(1.2f); // Total
                    });

                    // header
                    table.Header(h =>
                    {
                        void HC(string t) => h.Cell().Element(HeadCell).Text(t).FontSize(6.5f).Bold();
                        HC("Sno"); HC("Desg"); HC("Name"); HC("Port Tgt"); HC("Port Sales"); HC("Port%");
                        foreach (var b in rpt.Brands) { HC($"{Short(b.Code)} Ach%"); HC($"{Short(b.Code)} OB%"); }
                        HC("FB#"); HC("Quant"); HC("Qual"); HC("Total");
                    });

                    foreach (var r in rpt.Rows)
                    {
                        var bg = r.IsEligible ? Colors.White : Colors.Red.Lighten4;
                        void DC(string t, bool bold = false, bool left = false)
                        {
                            var cell = table.Cell().Background(bg).Element(BodyCell);
                            cell = left ? cell.AlignLeft() : cell.AlignRight();
                            var span = cell.Text(t).FontSize(6.5f);
                            if (bold) span.Bold();
                        }
                        DC(r.Sno.ToString());
                        DC(r.Desg, left: true);
                        DC(r.Name, left: true);
                        DC(M(r.PortfolioTarget));
                        DC(M(r.PortfolioSales));
                        DC(P(r.PortfolioAchPct));
                        foreach (var b in r.Brands)
                        {
                            DC(P(b.AchPct) + (b.Qualifies ? " ✓" : ""), bold: b.Qualifies);
                            DC(P(b.ObAchPct));
                        }
                        DC(r.FocusBrandAchCount.ToString());
                        DC(r.QuantIncentive == 0 ? "—" : M(r.QuantIncentive));
                        DC(r.QualIncentive == 0 ? "—" : M(r.QualIncentive));
                        DC(M(r.TotalIncentive), bold: true);
                    }
                });

                page.Footer().AlignRight().Text(t =>
                {
                    t.Span("Page ").FontSize(7); t.CurrentPageNumber().FontSize(7);
                    t.Span(" / ").FontSize(7); t.TotalPages().FontSize(7);
                });
            });
        }).GeneratePdf();

        return new ReportFile(bytes, FileName(rpt, "pdf"), "application/pdf");
    }

    private static IContainer HeadCell(IContainer c) =>
        c.Background(Colors.Grey.Lighten2).BorderBottom(0.5f).BorderColor(Colors.Grey.Medium)
         .PaddingVertical(2).PaddingHorizontal(2).AlignCenter().AlignMiddle();
    private static IContainer BodyCell(IContainer c) =>
        c.BorderBottom(0.25f).BorderColor(Colors.Grey.Lighten2).PaddingVertical(1.5f).PaddingHorizontal(2).AlignMiddle();

    private static string Short(string code) => code.Length <= 6 ? code : code[..6];
    private static string M(decimal? v) => v is null or 0 ? "" : Math.Round(v.Value, 0).ToString("#,##0");
    private static string P(decimal? v) => v is null ? "" : v.Value.ToString("0.0") + "%";

    private static string FileName(QuarterlyReportDto r, string ext)
    {
        var safe = $"{r.CompanyCode}_{r.PeriodCode}_Run{r.RunId}".Replace(' ', '_');
        foreach (var ch in Path.GetInvalidFileNameChars()) safe = safe.Replace(ch, '_');
        return $"Incentive_Report_{safe}.{ext}";
    }
}
