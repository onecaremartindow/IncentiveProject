using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public interface IRunService
{
    /// <summary>Executes calc.usp_RunPolicy and returns the new RunId.</summary>
    Task<int> ExecuteAsync(int policyVersionId, int periodId, CancellationToken ct = default);

    Task<IReadOnlyList<RunSummaryDto>> GetRunsAsync(int take = 50, CancellationToken ct = default);
    Task<RunResultsDto?> GetRunResultsAsync(int runId, CancellationToken ct = default);
}
