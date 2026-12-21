namespace IncentiveEngine.Domain;

// ---- Multi-source Oracle → SQL Server data-synchronization DTOs ----

/// <summary>Manual-trigger payload. For Monthly/Yearly sources, Year/Month target a specific
/// period; when omitted the service resolves them from configuration (previous month by default).
/// Full-snapshot sources ignore Year/Month.</summary>
public record OracleSyncRequest(int? Year, int? Month);

/// <summary>A configured Oracle data source (for the sources list / UI).</summary>
public record OracleSyncSourceDto(
    string Key,
    string DisplayName,
    string SourceObject,
    string TargetTable,
    string SyncMode,     // Monthly | Yearly | Full
    bool Enabled);

/// <summary>Outcome of synchronizing one source.</summary>
public record OracleSyncResult(
    long SyncLogId,
    string SourceKey,
    bool Success,
    int? Year,
    int? Month,
    int RowsRead,
    int RowsDeleted,
    int RowsInserted,
    long DurationMs,
    string Status,
    string TriggerType,
    string? ErrorMessage);

/// <summary>A row from the synchronization log (for monitoring executions).</summary>
public record OracleSyncLogDto(
    long SyncLogId,
    string SourceKey,
    string SourceView,
    string TargetTable,
    int? Year,
    int? Month,
    string TriggerType,
    string Status,
    int RowsRead,
    int RowsDeleted,
    int RowsInserted,
    DateTime StartedAt,
    DateTime? CompletedAt,
    long? DurationMs,
    string? ErrorMessage);
