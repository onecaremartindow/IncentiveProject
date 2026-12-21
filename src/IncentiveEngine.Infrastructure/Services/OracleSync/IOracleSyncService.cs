using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services.OracleSync;

public interface IOracleSyncService
{
    /// <summary>The configured data sources (metadata only).</summary>
    IReadOnlyList<OracleSyncSourceDto> ListSources();

    /// <summary>
    /// Synchronizes one source by its key. For Monthly/Yearly sources, <paramref name="year"/>/
    /// <paramref name="month"/> target a specific period; when null they are resolved from config.
    /// Full sources ignore them. Idempotent: the affected rows are replaced, never duplicated.
    /// Every run is recorded in stg.OracleSyncLog.
    /// </summary>
    Task<OracleSyncResult> SyncSourceAsync(string key, int? year, int? month, string triggerType, CancellationToken ct = default);

    /// <summary>Synchronizes all enabled sources, each independently (one failure does not stop the rest).</summary>
    Task<IReadOnlyList<OracleSyncResult>> SyncAllAsync(int? year, int? month, string triggerType, CancellationToken ct = default);

    /// <summary>Resolves the (year, month) to target from configuration, relative to <paramref name="now"/>.</summary>
    (int Year, int Month) ResolveTargetMonth(DateTime now);

    /// <summary>Most recent synchronization-log rows, newest first.</summary>
    Task<IReadOnlyList<OracleSyncLogDto>> GetRecentLogsAsync(int take = 50, CancellationToken ct = default);
}
