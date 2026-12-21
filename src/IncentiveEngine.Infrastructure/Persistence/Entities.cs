using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Persistence;

// POCOs mapped to the EXISTING database (database-first). No migrations are ever
// generated or applied from here - the schema is owned by the SQL scripts in /database.

[Table("Company", Schema = "cfg")]
public class Company
{
    [Key] public int CompanyId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsActive { get; set; }
}

[Table("RoleGroup", Schema = "cfg")]
public class RoleGroup
{
    [Key] public int RoleGroupId { get; set; }
    public int CompanyId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsSupervisor { get; set; }
}

[Table("Product", Schema = "cfg")]
public class Product
{
    [Key] public int ProductId { get; set; }
    public int BusinessUnitId { get; set; }
    public int? BrandFamilyId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsFocusedBrand { get; set; }
    public bool IsNewLaunch { get; set; }
    public bool IsActive { get; set; } = true;   // deactivated products drop out of FUTURE calcs
    // Reference-mapping link to the Oracle masters (see 31/33 scripts). Nullable: a
    // synthetic product that has no Oracle counterpart leaves these unset.
    public string? SourcePrdId { get; set; }   // -> stg.Products.PRDID
    public string? SourceGrpId { get; set; }   // -> stg.ProductGroups.GRPID (brand family)
}

[Table("BrandFamily", Schema = "cfg")]
public class BrandFamily
{
    [Key] public int BrandFamilyId { get; set; }
    public int BusinessUnitId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsFocused { get; set; }
    public bool IsActive { get; set; } = true;   // deactivated families drop out of FUTURE calcs
    public string? SourceGrpId { get; set; }      // optional -> stg.ProductGroups.GRPID
}

[Table("Role", Schema = "cfg")]
public class Role
{
    [Key] public int RoleId { get; set; }
    public int CompanyId { get; set; }
    public int RoleGroupId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
}

[Table("SalesActual", Schema = "calc")]
public class SalesActual
{
    [Key] public long SalesActualId { get; set; }
    public int PeriodId { get; set; }
    public int EmployeeId { get; set; }
    public int ProductId { get; set; }
    public decimal TargetValue { get; set; }
    public decimal ActualValue { get; set; }
    public decimal? PrevQtrAvgMonthlyValue { get; set; }
    public decimal? FollowUpMonthValue { get; set; }
}

// Raw monthly Unique Chemist Counts (one row per employee x focus brand x month).
// InQuarter=0 is the single Dec lead-in month the first GOLM needs; 1 = evaluated quarter.
[Table("UccMonthly", Schema = "calc")]
public class UccMonthly
{
    [Key] public long UccMonthlyId { get; set; }
    public int PeriodId { get; set; }
    public int EmployeeId { get; set; }
    public int BrandFamilyId { get; set; }
    public DateTime MonthStart { get; set; }
    public bool InQuarter { get; set; }
    public int UccCount { get; set; }
}

// Prior full quarter's UCC total per employee x focus brand (the GOLQ denominator).
[Keyless]
[Table("UccPriorQuarter", Schema = "calc")]
public class UccPriorQuarter
{
    public int PeriodId { get; set; }
    public int EmployeeId { get; set; }
    public int BrandFamilyId { get; set; }
    public int PrevQtrUccTotal { get; set; }
}

[Table("Policy", Schema = "cfg")]
public class Policy
{
    [Key] public int PolicyId { get; set; }
    public int CompanyId { get; set; }
    public int? BusinessUnitId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public string PolicyType { get; set; } = "";
    public string Frequency { get; set; } = "";
    public bool IsActive { get; set; }
}

[Table("PolicyVersion", Schema = "cfg")]
public class PolicyVersion
{
    [Key] public int PolicyVersionId { get; set; }
    public int PolicyId { get; set; }
    public int VersionNo { get; set; }
    public DateOnly EffectiveFrom { get; set; }
    public DateOnly? EffectiveTo { get; set; }
    public string Status { get; set; } = "";
    public string? ApprovedBy { get; set; }
    public DateTime? ApprovedAt { get; set; }
    public string? Notes { get; set; }
    public DateTime CreatedAt { get; set; }
}

[Table("Period", Schema = "cfg")]
public class Period
{
    [Key] public int PeriodId { get; set; }
    public int CompanyId { get; set; }
    public string PeriodType { get; set; } = "";
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
}

[Table("PolicyComponent", Schema = "cfg")]
public class PolicyComponent
{
    [Key] public int ComponentId { get; set; }
    public int PolicyVersionId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public string ComponentType { get; set; } = "";
    public int? RoleGroupId { get; set; }
    public int? ProductId { get; set; }
    public int? BrandFamilyId { get; set; }
    public int? AchievementScaleId { get; set; }
    public int SequenceNo { get; set; }
    public bool IsActive { get; set; }
    public string? ParamsJson { get; set; }
}

[Table("SlabSet", Schema = "cfg")]
public class SlabSet
{
    [Key] public int SlabSetId { get; set; }
    public int PolicyVersionId { get; set; }
    public int? ComponentId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public string SlabKind { get; set; } = "";
    public string CalcMethod { get; set; } = "";
    public string MetricType { get; set; } = "";
    public string OutputType { get; set; } = "";
    public string? Notes { get; set; }
}

[Table("Slab", Schema = "cfg")]
public class Slab
{
    [Key] public int SlabId { get; set; }
    public int SlabSetId { get; set; }
    public string? QualifierKey { get; set; }
    public int SlabNo { get; set; }
    [Column(TypeName = "decimal(18,4)")] public decimal LowerBound { get; set; }
    [Column(TypeName = "decimal(18,4)")] public decimal? UpperBound { get; set; }
    public bool IsTopSlab { get; set; }
    [Column(TypeName = "decimal(18,4)")] public decimal OutputValue { get; set; }
    [Column(TypeName = "decimal(18,4)")] public decimal? TopBaseThreshold { get; set; }
    public string? Label { get; set; }
}

[Table("RuleDef", Schema = "cfg")]
public class RuleDef
{
    [Key] public int RuleId { get; set; }
    public int PolicyVersionId { get; set; }
    public int? ComponentId { get; set; }
    public string RuleType { get; set; } = "";
    public string RuleScope { get; set; } = "";
    public string MetricCode { get; set; } = "";
    public string Operator { get; set; } = "";
    [Column(TypeName = "decimal(18,4)")] public decimal? ThresholdNumeric { get; set; }
    public string? ThresholdText { get; set; }
    public string Effect { get; set; } = "";
    public int SequenceNo { get; set; }
    public string? Description { get; set; }
    public string? ParamsJson { get; set; }
}

[Table("Employee", Schema = "calc")]
public class Employee
{
    [Key] public int EmployeeId { get; set; }
    public int CompanyId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public int RoleId { get; set; }
    public int PrimaryBusinessUnitId { get; set; }
    public bool IsActive { get; set; }
}

[Table("ExecutionRun", Schema = "calc")]
public class ExecutionRun
{
    [Key] public int RunId { get; set; }
    public int PolicyVersionId { get; set; }
    public int PeriodId { get; set; }
    public int CompanyId { get; set; }
    public string RunBy { get; set; } = "";
    public DateTime RunAt { get; set; }
    public string Status { get; set; } = "";
    public string? Notes { get; set; }
}

[Table("CalculationResult", Schema = "calc")]
public class CalculationResult
{
    [Key] public int ResultId { get; set; }
    public int RunId { get; set; }
    public int EmployeeId { get; set; }
    public bool IsEligible { get; set; }
    public string? IneligibleReason { get; set; }
    public decimal? PortfolioAchievementPct { get; set; }
    public string? FocusedBrandQualifier { get; set; }
    public decimal QuantIncentive { get; set; }
    public decimal QualIncentive { get; set; }
    public decimal PerPackIncentive { get; set; }
    public decimal BrandIncentive { get; set; }
    public decimal OtherIncentive { get; set; }
    public decimal GrossIncentive { get; set; }
    public decimal DisqualificationAmount { get; set; }
    public decimal SfeDeduction { get; set; }
    public decimal PayrollDeduction { get; set; }
    public decimal TotalIncentive { get; set; }   // net payable = gross - disqualification - SFE - payroll
}

[Table("CalculationResultDetail", Schema = "calc")]
public class CalculationResultDetail
{
    [Key] public long DetailId { get; set; }
    public int ResultId { get; set; }
    public int? ComponentId { get; set; }
    public int? ProductId { get; set; }
    public string LineType { get; set; } = "";
    public decimal? MetricValue { get; set; }
    public int? SlabNo { get; set; }
    public string? SlabLabel { get; set; }
    public decimal BaseAmount { get; set; }
    public decimal MultiplierApplied { get; set; }
    public decimal LineAmount { get; set; }
    public string? Notes { get; set; }
}

[Table("ExecutionLog", Schema = "audit")]
public class ExecutionLog
{
    [Key] public long LogId { get; set; }
    public int? RunId { get; set; }
    public int? ResultId { get; set; }
    public string LogLevel { get; set; } = "";
    public string? StepCode { get; set; }
    public string Message { get; set; } = "";
    public DateTime CreatedAt { get; set; }
}

[Table("ConfigHistory", Schema = "audit")]
public class ConfigHistory
{
    [Key] public long HistoryId { get; set; }
    public string EntityType { get; set; } = "";
    public int? EntityId { get; set; }
    public string Action { get; set; } = "";
    public string? OldValueJson { get; set; }
    public string? NewValueJson { get; set; }
}

// Application login account (database-first; owned by database/15_auth_users.sql).
[Table("AppUser", Schema = "auth")]
public class AppUser
{
    [Key] public int UserId { get; set; }
    public string Username { get; set; } = "";
    public string DisplayName { get; set; } = "";
    public string PasswordHash { get; set; } = "";
    public string PasswordSalt { get; set; } = "";
    public string Role { get; set; } = "";       // "Admin" | "CompanyUser"
    public int? CompanyId { get; set; }           // null for Admin (all companies)
    public bool IsActive { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime? LastLoginAt { get; set; }
}

[Table("BusinessUnit", Schema = "cfg")]
public class BusinessUnit
{
    [Key] public int BusinessUnitId { get; set; }
    public int CompanyId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsActive { get; set; }
}

[Table("AchievementBonusScale", Schema = "cfg")]
public class AchievementBonusScale
{
    [Key] public int ScaleId { get; set; }
    public int PolicyVersionId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    [Column(TypeName = "decimal(9,4)")] public decimal? CapBonusPct { get; set; }
}

[Table("AchievementBonusPoint", Schema = "cfg")]
public class AchievementBonusPoint
{
    [Key] public int PointId { get; set; }
    public int ScaleId { get; set; }
    [Column(TypeName = "decimal(9,2)")] public decimal AchievementPct { get; set; }
    [Column(TypeName = "decimal(9,2)")] public decimal BonusPct { get; set; }
}

[Table("Multiplier", Schema = "cfg")]
public class Multiplier
{
    [Key] public int MultiplierId { get; set; }
    public int PolicyVersionId { get; set; }
    public string Code { get; set; } = "";
    public string Name { get; set; } = "";
    public int? AppliesToRoleGroupId { get; set; }
    public string Condition { get; set; } = "";
    [Column(TypeName = "decimal(9,4)")] public decimal Factor { get; set; }
    public bool DivideByReportingCount { get; set; }
    public string? ComponentTypeFilter { get; set; }
}

[Table("FocusedBrandQualifier", Schema = "cfg")]
public class FocusedBrandQualifier
{
    [Key] public int QualifierId { get; set; }
    public int ComponentId { get; set; }
    public int BrandFamilyId { get; set; }
    public string ThresholdMetric { get; set; } = "";
    [Column(TypeName = "decimal(9,2)")] public decimal ThresholdValue { get; set; }
}
