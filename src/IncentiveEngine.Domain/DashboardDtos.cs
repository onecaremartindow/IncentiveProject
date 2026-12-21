namespace IncentiveEngine.Domain;

// ---- Analytical dashboard DTOs (aggregated from the latest run per company) ----

// Dashboard filter selection. All members optional; null/blank = "no filter / all".
//   CompanyId      - restrict to one company (company users are always scoped to theirs)
//   Year           - calendar year of the scored period (from Period.StartDate)
//   Frequency      - policy cadence: "Monthly" | "Quarterly"
//   BusinessUnitId - the policy's business unit (depends on the selected company)
//   EmployeeSearch - free-text match on employee name or code
public record DashboardQuery(
    int? CompanyId = null,
    int? Year = null,
    string? Frequency = null,
    int? BusinessUnitId = null,
    string? EmployeeSearch = null);

// A business unit (Company -> BusinessUnit), used to populate the dependent BU filter.
public record BusinessUnitDto(int BusinessUnitId, int CompanyId, string Code, string Name);

// Valid filter values for the current company scope, used to populate the dropdowns.
// Dependent: pass a CompanyId to get only that company's years / frequencies / BUs.
public record DashboardFilterOptionsDto(
    IReadOnlyList<int> Years,
    IReadOnlyList<string> Frequencies,
    IReadOnlyList<BusinessUnitDto> BusinessUnits);

// Headline KPIs across the scope (one company, or all for an admin).
public record DashboardKpiDto(
    decimal TotalPayout,
    int EmployeeCount,
    int EligibleCount,
    decimal EligiblePct,
    decimal AvgAchievementPct,
    int RunCount,
    int CompanyCount);

// Per-company roll-up (for the admin's company-wise comparison).
public record CompanyPerformanceDto(
    int CompanyId, string Code, string Name,
    decimal TotalPayout, int EmployeeCount, int EligibleCount, decimal AvgAchievementPct);

// Incentive make-up, summed across the scope's latest results.
public record IncentiveCompositionDto(
    decimal Quant, decimal Qual, decimal PerPack, decimal Brand, decimal Other);

// One point on the payout growth-trend line (latest run of each period).
public record PayoutTrendPointDto(
    string PeriodCode, string PeriodName, DateOnly StartDate,
    string CompanyCode, decimal TotalPayout, int EmployeeCount);

// Target vs. achievement roll-up per company for the scored period.
public record TargetAchievementDto(
    int CompanyId, string CompanyCode,
    decimal TotalTarget, decimal TotalActual, decimal AchievementPct);

// A top earner in the scored run.
public record TopEmployeeDto(
    string EmployeeCode, string EmployeeName, string CompanyCode,
    decimal TotalIncentive, bool IsEligible);

public record DashboardDto(
    DashboardKpiDto Kpis,
    IReadOnlyList<CompanyPerformanceDto> Companies,
    IncentiveCompositionDto Composition,
    IReadOnlyList<PayoutTrendPointDto> Trend,
    IReadOnlyList<TargetAchievementDto> TargetVsAchievement,
    IReadOnlyList<TopEmployeeDto> TopEmployees,
    bool HasData);
