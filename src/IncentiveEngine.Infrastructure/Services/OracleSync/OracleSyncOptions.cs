namespace IncentiveEngine.Infrastructure.Services.OracleSync;

/// <summary>
/// Configuration for the centralized Oracle → SQL Server data-synchronization service.
/// Bound from the "OracleSync" section of appsettings. The Oracle credentials live ONLY here
/// (never in source) — fill <see cref="OracleConnectionString"/> and flip <see cref="Enabled"/>
/// to true to activate the nightly scheduler. New Oracle tables are added by appending to
/// <see cref="Sources"/> — no code change required.
/// </summary>
public sealed class OracleSyncOptions
{
    public const string SectionName = "OracleSync";

    /// <summary>Master switch for the nightly scheduler. Manual triggers work regardless.</summary>
    public bool Enabled { get; set; }

    /// <summary>ODP.NET connection string for the Oracle source.</summary>
    public string OracleConnectionString { get; set; } = "";

    /// <summary>Local time-of-day (HH:mm) for the nightly automated sync of all sources.</summary>
    public string NightlyAt { get; set; } = "02:00";

    /// <summary>Run a full sync of all sources immediately on application startup.</summary>
    public bool RunOnStartup { get; set; }

    /// <summary>How the service picks the target month for Monthly/Yearly sources when none is
    /// given: PreviousMonth (default) | CurrentMonth | Fixed.</summary>
    public string TargetMonthMode { get; set; } = "PreviousMonth";

    public int? FixedYear { get; set; }
    public int? FixedMonth { get; set; }

    public long OracleFetchSize { get; set; } = 4 * 1024 * 1024;
    public int BulkCopyBatchSize { get; set; } = 5000;
    public int CommandTimeoutSeconds { get; set; } = 600;

    /// <summary>The configured Oracle data sources.</summary>
    public List<OracleSourceOptions> Sources { get; set; } = new();
}

/// <summary>One Oracle source → SQL Server landing table mapping.</summary>
public sealed class OracleSourceOptions
{
    /// <summary>Short stable id used in URLs/UI, e.g. "gmv", "tso_calls".</summary>
    public string Key { get; set; } = "";

    /// <summary>Human-friendly name for the UI.</summary>
    public string DisplayName { get; set; } = "";

    /// <summary>Fully-qualified Oracle object (schema.table/view), e.g. "SAS.TSO_CALLS".</summary>
    public string SourceObject { get; set; } = "";

    /// <summary>Target SQL Server schema (auto-created if missing).</summary>
    public string TargetSchema { get; set; } = "stg";

    /// <summary>Target SQL Server landing table (auto-created from the Oracle object's schema).</summary>
    public string TargetTable { get; set; } = "";

    /// <summary>
    /// Monthly = filter + replace by (Year, Month); Yearly = filter + replace by (Year);
    /// Full = snapshot replace (whole table, no period filter).
    /// </summary>
    public string SyncMode { get; set; } = "Monthly";

    /// <summary>Year filter column (for Monthly/Yearly). Default "YEAR".</summary>
    public string YearColumn { get; set; } = "YEAR";

    /// <summary>Month filter column (for Monthly). Default "MONTH".</summary>
    public string MonthColumn { get; set; } = "MONTH";

    /// <summary>Whether this source participates in the nightly "all" sync and is listed as active.</summary>
    public bool Enabled { get; set; } = true;
}
