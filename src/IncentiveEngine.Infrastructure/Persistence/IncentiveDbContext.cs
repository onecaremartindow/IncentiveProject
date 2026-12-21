using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Persistence;

public class IncentiveDbContext(DbContextOptions<IncentiveDbContext> options) : DbContext(options)
{
    public DbSet<Company> Companies => Set<Company>();
    public DbSet<RoleGroup> RoleGroups => Set<RoleGroup>();
    public DbSet<Product> Products => Set<Product>();
    public DbSet<BrandFamily> BrandFamilies => Set<BrandFamily>();
    public DbSet<Role> Roles => Set<Role>();
    public DbSet<SalesActual> SalesActuals => Set<SalesActual>();
    public DbSet<Policy> Policies => Set<Policy>();
    public DbSet<PolicyVersion> PolicyVersions => Set<PolicyVersion>();
    public DbSet<Period> Periods => Set<Period>();
    public DbSet<PolicyComponent> Components => Set<PolicyComponent>();
    public DbSet<SlabSet> SlabSets => Set<SlabSet>();
    public DbSet<Slab> Slabs => Set<Slab>();
    public DbSet<RuleDef> Rules => Set<RuleDef>();
    public DbSet<Employee> Employees => Set<Employee>();
    public DbSet<ExecutionRun> Runs => Set<ExecutionRun>();
    public DbSet<CalculationResult> Results => Set<CalculationResult>();
    public DbSet<CalculationResultDetail> ResultDetails => Set<CalculationResultDetail>();
    public DbSet<ExecutionLog> ExecutionLogs => Set<ExecutionLog>();
    public DbSet<ConfigHistory> ConfigHistory => Set<ConfigHistory>();
    public DbSet<BusinessUnit> BusinessUnits => Set<BusinessUnit>();
    public DbSet<AchievementBonusScale> AchievementScales => Set<AchievementBonusScale>();
    public DbSet<AchievementBonusPoint> AchievementPoints => Set<AchievementBonusPoint>();
    public DbSet<Multiplier> Multipliers => Set<Multiplier>();
    public DbSet<FocusedBrandQualifier> FocusedBrandQualifiers => Set<FocusedBrandQualifier>();
    public DbSet<UccMonthly> UccMonthly => Set<UccMonthly>();
    public DbSet<UccPriorQuarter> UccPriorQuarter => Set<UccPriorQuarter>();
    public DbSet<AppUser> AppUsers => Set<AppUser>();
}
