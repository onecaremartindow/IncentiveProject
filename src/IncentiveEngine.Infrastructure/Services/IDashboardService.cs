using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public interface IDashboardService
{
    // Aggregated analytics for the given filter. query.CompanyId null = all companies
    // (admin scope); otherwise restricted to that single company. Year / Frequency /
    // BusinessUnitId / EmployeeSearch further narrow the dataset.
    Task<DashboardDto> GetDashboardAsync(DashboardQuery query, CancellationToken ct = default);

    // Valid filter values for the dropdowns, optionally scoped to one company so the
    // Business Unit / Year / Policy Type lists depend on the selected company.
    Task<DashboardFilterOptionsDto> GetFilterOptionsAsync(int? companyId, CancellationToken ct = default);
}
