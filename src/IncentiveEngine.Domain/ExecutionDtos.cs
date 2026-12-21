namespace IncentiveEngine.Domain;

// ---- Execution-side DTOs (runs, results, audit) ----

public record RunRequest(int PolicyVersionId, int PeriodId);

public record RunSummaryDto(
    int RunId, int PolicyVersionId, int PeriodId, int CompanyId,
    string CompanyCode, string PolicyName, string PeriodCode,
    string RunBy, DateTime RunAt, string Status,
    int ResultCount, decimal TotalPayout);

public record ResultDetailDto(
    long DetailId, string LineType, string? Item,
    decimal? MetricValue, string? SlabLabel,
    decimal BaseAmount, decimal MultiplierApplied, decimal LineAmount, string? Notes);

public record ResultDto(
    int ResultId, int EmployeeId, string EmployeeCode, string EmployeeName,
    bool IsEligible, string? IneligibleReason,
    decimal? PortfolioAchievementPct, string? FocusedBrandQualifier,
    decimal QuantIncentive, decimal QualIncentive, decimal PerPackIncentive,
    decimal BrandIncentive, decimal OtherIncentive,
    decimal GrossIncentive, decimal DisqualificationAmount, decimal SfeDeduction, decimal PayrollDeduction,
    decimal TotalIncentive, // net payable = gross - disqualification - SFE/coverage - payroll
    IReadOnlyList<ResultDetailDto> Details);

public record ExecutionLogDto(
    long LogId, int? ResultId, string LogLevel, string? StepCode,
    string Message, DateTime CreatedAt);

public record RunResultsDto(
    RunSummaryDto Summary,
    IReadOnlyList<ResultDto> Results,
    IReadOnlyList<ExecutionLogDto> Logs);
