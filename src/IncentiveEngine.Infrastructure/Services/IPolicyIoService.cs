using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public interface IPolicyIoService
{
    /// <summary>Exports a policy version as a multi-sheet Excel workbook that can be edited and re-imported.</summary>
    Task<ReportFile?> ExportAsync(int policyVersionId, CancellationToken ct = default);

    /// <summary>Imports a policy workbook. Overwrites the matching version in place (or creates it if absent).</summary>
    Task<PolicyImportResultDto> ImportAsync(Stream workbook, CancellationToken ct = default);
}
