namespace IncentiveEngine.Domain;

// ---- Reporting DTOs (the BH-style quarterly incentive report) ----

// A focused brand family that becomes a grouped column block in the report.
public record ReportBrandColumn(int BrandFamilyId, string Code, string Name);

// One focused brand's numbers for one employee.
public record ReportBrandCell(
    decimal? Target, decimal? Sales, decimal? AchPct,       // value achievement
    decimal? ObTarget, decimal? ObSales, decimal? ObAchPct, // observation (follow-up) month
    bool Qualifies);                                        // counted toward the quant tier

public record ReportRow(
    int Sno, string Desg, string EmpCode, string Name,
    bool IsEligible, string? IneligibleReason,
    decimal? PortfolioTarget, decimal? PortfolioSales, decimal? PortfolioAchPct,
    int FocusBrandAchCount, string? Tier,
    IReadOnlyList<ReportBrandCell> Brands,
    decimal QuantIncentive, decimal QualIncentive, decimal TotalIncentive);

public record QuarterlyReportDto(
    int RunId, string CompanyCode, string PolicyName, int VersionNo,
    string PeriodCode, string PeriodName, DateTime RunAt, string RunBy,
    IReadOnlyList<ReportBrandColumn> Brands,
    IReadOnlyList<ReportRow> Rows,
    decimal TotalQuant, decimal TotalQual, decimal TotalPayout, int EmployeeCount);

// ---- Qualitative UCC (Unique Chemist Count) GOLM/GOLQ sheet ----
// One focus brand's chemist-count growth for one employee.
//   Counts  : raw UCC per month, aligned to UccReportDto.MonthLabels (lead-in then in-quarter)
//   GolmPct : month-over-month growth %, aligned to Counts (null at the lead-in month)
//   GOLQ    : quarter-over-quarter growth % (CurrQtrUcc vs PrevQtrUcc)
public record UccBrandBlock(
    int BrandFamilyId, string Code, string Name,
    IReadOnlyList<int?> Counts,
    IReadOnlyList<decimal?> GolmPct,
    int? PrevQtrUcc, int? CurrQtrUcc, decimal? GolqPct,
    int PositiveGolmMonths, bool Qualifies);

public record UccRow(
    int Sno, string Desg, string EmpCode, string Name, bool IsEligible,
    decimal? PortfolioTarget, decimal? PortfolioSales, decimal? PortfolioAchPct,
    IReadOnlyList<UccBrandBlock> Brands, int GolqAchCount, decimal QualIncentive);

public record UccReportDto(
    IReadOnlyList<ReportBrandColumn> Brands,  // focus brands with UCC data, in block order
    IReadOnlyList<string> MonthLabels,        // lead-in month(s) first, then in-quarter months
    int LeadInCount,                          // number of lead-in months (indexes 0..LeadInCount-1)
    decimal GolqThresholdPct,                 // GOLQ qualify threshold (14.5% for BH-1)
    IReadOnlyList<UccRow> Rows);
