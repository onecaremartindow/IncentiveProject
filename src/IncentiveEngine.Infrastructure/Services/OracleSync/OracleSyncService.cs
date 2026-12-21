using System.Data.Common;
using System.Diagnostics;
using System.Text;
using IncentiveEngine.Domain;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Oracle.ManagedDataAccess.Client;

namespace IncentiveEngine.Infrastructure.Services.OracleSync;

/// <summary>
/// Centralized Oracle → SQL Server synchronization. Each configured source is pulled with a
/// streaming <see cref="SqlBulkCopy"/> into a landing table that is auto-created from the Oracle
/// object's column schema on first run, so column mapping and data types stay faithful without
/// being hard-coded. Three modes, chosen per source in config:
///   • Monthly — replace the (Year, Month) partition.
///   • Yearly  — replace the (Year) partition.
///   • Full    — snapshot replace (whole table).
/// All replaces run inside one transaction (delete-then-insert), so a re-run never duplicates.
/// Every run is recorded in stg.OracleSyncLog.
/// </summary>
public sealed class OracleSyncService : IOracleSyncService
{
    private readonly OracleSyncOptions _opt;
    private readonly string _sqlConnString;
    private readonly ILogger<OracleSyncService> _log;

    public OracleSyncService(IConfiguration config, OracleSyncOptions options, ILogger<OracleSyncService> log)
    {
        _opt = options;
        _log = log;
        _sqlConnString = config.GetConnectionString("IncentiveDb")
            ?? throw new InvalidOperationException("Connection string 'IncentiveDb' is not configured.");
    }

    public IReadOnlyList<OracleSyncSourceDto> ListSources() =>
        _opt.Sources.Select(s => new OracleSyncSourceDto(
            s.Key, string.IsNullOrWhiteSpace(s.DisplayName) ? s.Key : s.DisplayName,
            s.SourceObject, $"{s.TargetSchema}.{s.TargetTable}", s.SyncMode, s.Enabled)).ToList();

    public (int Year, int Month) ResolveTargetMonth(DateTime now)
    {
        switch ((_opt.TargetMonthMode ?? "PreviousMonth").Trim().ToLowerInvariant())
        {
            case "currentmonth":
                return (now.Year, now.Month);
            case "fixed":
                if (_opt.FixedYear is int fy && _opt.FixedMonth is int fm && fm is >= 1 and <= 12)
                    return (fy, fm);
                goto default;
            default:
                var prev = new DateTime(now.Year, now.Month, 1).AddMonths(-1);
                return (prev.Year, prev.Month);
        }
    }

    public async Task<OracleSyncResult> SyncSourceAsync(string key, int? year, int? month, string triggerType, CancellationToken ct = default)
    {
        var src = _opt.Sources.FirstOrDefault(s => string.Equals(s.Key, key, StringComparison.OrdinalIgnoreCase));
        if (src is null)
            return new OracleSyncResult(0, key, false, year, month, 0, 0, 0, 0, "Failed", triggerType,
                $"No Oracle source is configured with key '{key}'.");
        return await CoreSyncAsync(src, year, month, triggerType, ct);
    }

    public async Task<IReadOnlyList<OracleSyncResult>> SyncAllAsync(int? year, int? month, string triggerType, CancellationToken ct = default)
    {
        var results = new List<OracleSyncResult>();
        foreach (var src in _opt.Sources.Where(s => s.Enabled))
        {
            ct.ThrowIfCancellationRequested();
            results.Add(await CoreSyncAsync(src, year, month, triggerType, ct));
        }
        return results;
    }

    // ----------------------------------------------------------------------------------
    // Core sync for one source
    // ----------------------------------------------------------------------------------
    private async Task<OracleSyncResult> CoreSyncAsync(OracleSourceOptions src, int? year, int? month, string triggerType, CancellationToken ct)
    {
        var mode = (src.SyncMode ?? "Monthly").Trim().ToLowerInvariant();
        var (resY, resM) = ResolveTargetMonth(DateTime.Now);
        int yr = year ?? resY, mo = month ?? resM;
        int? effYear = mode is "monthly" or "yearly" ? yr : null;
        int? effMonth = mode == "monthly" ? mo : null;

        var sw = Stopwatch.StartNew();
        var logId = await InsertRunningLogAsync(src, effYear, effMonth, triggerType, ct);
        int rowsDeleted = 0, rowsInserted = 0;

        try
        {
            if (string.IsNullOrWhiteSpace(_opt.OracleConnectionString))
                throw new InvalidOperationException(
                    "OracleSync.OracleConnectionString is not configured. Supply the Oracle credentials in appsettings.");

            // --- 1. Open Oracle and stream the source rows --------------------------------
            await using var ora = new OracleConnection(_opt.OracleConnectionString);
            await ora.OpenAsync(ct);

            await using var oraCmd = ora.CreateCommand();
            oraCmd.BindByName = true;
            oraCmd.CommandTimeout = _opt.CommandTimeoutSeconds;
            // Unquoted identifiers so Oracle folds casing to the object's own (avoids ORA-00904).
            var where = mode switch
            {
                "monthly" => $"WHERE {src.YearColumn} = :p_year AND {src.MonthColumn} = :p_month",
                "yearly" => $"WHERE {src.YearColumn} = :p_year",
                _ => ""
            };
            oraCmd.CommandText = $"SELECT * FROM {src.SourceObject} {where}";
            if (mode is "monthly" or "yearly") oraCmd.Parameters.Add(new OracleParameter("p_year", effYear));
            if (mode == "monthly") oraCmd.Parameters.Add(new OracleParameter("p_month", effMonth));

            await using var reader = (OracleDataReader)await oraCmd.ExecuteReaderAsync(ct);
            reader.FetchSize = _opt.OracleFetchSize;

            var columns = reader.GetColumnSchema();
            if (columns.Count == 0)
                throw new InvalidOperationException($"Source {src.SourceObject} returned no columns.");

            // --- 2. Ensure the landing table exists (mirror of the source schema) ----------
            await using (var sql = new SqlConnection(_sqlConnString))
            {
                await sql.OpenAsync(ct);
                await EnsureTargetTableAsync(sql, src, mode, columns, ct);
            }

            // --- 3. Replace the affected rows, then bulk-insert, in one transaction ---------
            await using var dest = new SqlConnection(_sqlConnString);
            await dest.OpenAsync(ct);
            await using var tran = (SqlTransaction)await dest.BeginTransactionAsync(ct);

            var delWhere = mode switch
            {
                "monthly" => $"WHERE [{src.YearColumn}] = @y AND [{src.MonthColumn}] = @m",
                "yearly" => $"WHERE [{src.YearColumn}] = @y",
                _ => ""
            };
            await using (var del = dest.CreateCommand())
            {
                del.Transaction = tran;
                del.CommandTimeout = _opt.CommandTimeoutSeconds;
                del.CommandText = $"DELETE FROM {Fqn(src)} {delWhere};";
                if (mode is "monthly" or "yearly") del.Parameters.Add(new SqlParameter("@y", effYear));
                if (mode == "monthly") del.Parameters.Add(new SqlParameter("@m", effMonth));
                rowsDeleted = await del.ExecuteNonQueryAsync(ct);
            }

            using (var bulk = new SqlBulkCopy(dest, SqlBulkCopyOptions.Default, tran)
            {
                DestinationTableName = Fqn(src),
                BatchSize = _opt.BulkCopyBatchSize,
                BulkCopyTimeout = _opt.CommandTimeoutSeconds,
                EnableStreaming = true
            })
            {
                foreach (var c in columns)
                    bulk.ColumnMappings.Add(c.ColumnName, c.ColumnName);
                await bulk.WriteToServerAsync(reader, ct);
                rowsInserted = bulk.RowsCopied;
            }

            await tran.CommitAsync(ct);
            sw.Stop();

            await CompleteLogAsync(logId, "Success", rowsInserted, rowsDeleted, rowsInserted, sw.ElapsedMilliseconds, null, ct);
            _log.LogInformation("Oracle sync OK [{Key}/{Mode}]: {Src} -> {Target} (deleted {Del}, inserted {Ins}) in {Ms} ms",
                src.Key, mode, src.SourceObject, Fqn(src), rowsDeleted, rowsInserted, sw.ElapsedMilliseconds);

            return new OracleSyncResult(logId, src.Key, true, effYear, effMonth, rowsInserted, rowsDeleted, rowsInserted,
                sw.ElapsedMilliseconds, "Success", triggerType, null);
        }
        catch (Exception ex)
        {
            sw.Stop();
            await CompleteLogAsync(logId, "Failed", 0, rowsDeleted, rowsInserted, sw.ElapsedMilliseconds, ex.Message, ct);
            _log.LogError(ex, "Oracle sync FAILED [{Key}]: {Src}", src.Key, src.SourceObject);
            return new OracleSyncResult(logId, src.Key, false, effYear, effMonth, 0, rowsDeleted, rowsInserted,
                sw.ElapsedMilliseconds, "Failed", triggerType, ex.Message);
        }
    }

    private static string Fqn(OracleSourceOptions src) => $"[{src.TargetSchema}].[{src.TargetTable}]";

    // ----------------------------------------------------------------------------------
    // Landing-table auto-creation
    // ----------------------------------------------------------------------------------
    private async Task EnsureTargetTableAsync(SqlConnection sql, OracleSourceOptions src, string mode,
        IReadOnlyList<DbColumn> columns, CancellationToken ct)
    {
        await using (var sc = sql.CreateCommand())
        {
            sc.CommandText = "IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = @s) EXEC('CREATE SCHEMA [' + @s + ']');";
            sc.Parameters.Add(new SqlParameter("@s", src.TargetSchema));
            await sc.ExecuteNonQueryAsync(ct);
        }

        await using (var chk = sql.CreateCommand())
        {
            chk.CommandText = "SELECT OBJECT_ID(@fqn, 'U');";
            chk.Parameters.Add(new SqlParameter("@fqn", $"{src.TargetSchema}.{src.TargetTable}"));
            var result = await chk.ExecuteScalarAsync(ct);
            if (result is not null && result != DBNull.Value)
                return; // already present
        }

        var sb = new StringBuilder();
        sb.Append($"CREATE TABLE {Fqn(src)} (\n");
        foreach (var c in columns)
        {
            var nullable = (c.AllowDBNull ?? true) ? "NULL" : "NOT NULL";
            sb.Append($"    [{c.ColumnName}] {MapSqlType(c)} {nullable},\n");
        }
        sb.Append("    [SyncedAt] DATETIME2(0) NOT NULL DEFAULT (SYSUTCDATETIME())\n);");

        await using (var crt = sql.CreateCommand())
        {
            crt.CommandText = sb.ToString();
            crt.CommandTimeout = _opt.CommandTimeoutSeconds;
            await crt.ExecuteNonQueryAsync(ct);
        }

        // Index the partition key (Monthly/Yearly) so the per-period DELETE stays fast.
        string? idxCols = mode switch
        {
            "monthly" => $"[{src.YearColumn}], [{src.MonthColumn}]",
            "yearly" => $"[{src.YearColumn}]",
            _ => null
        };
        if (idxCols is not null)
        {
            await using var idx = sql.CreateCommand();
            idx.CommandText = $"CREATE INDEX [IX_{src.TargetTable}_Period] ON {Fqn(src)} ({idxCols});";
            try { await idx.ExecuteNonQueryAsync(ct); }
            catch (Exception ex) { _log.LogWarning(ex, "Could not create partition index on {Target} (continuing).", Fqn(src)); }
        }

        _log.LogInformation("Auto-created landing table {Target} with {Count} source columns ({Mode}).",
            Fqn(src), columns.Count, mode);
    }

    private static string MapSqlType(DbColumn c)
    {
        var t = Nullable.GetUnderlyingType(c.DataType!) ?? c.DataType!;

        if (t == typeof(string) || t == typeof(char))
        {
            var size = c.ColumnSize ?? -1;
            return size is > 0 and <= 4000 ? $"NVARCHAR({size})" : "NVARCHAR(MAX)";
        }
        if (t == typeof(decimal))
        {
            var prec = c.NumericPrecision is int p and >= 1 and <= 38 ? p : 38;
            int scale = 6;
            if (c.NumericScale is int s && s >= 0)
                scale = Math.Min(s, Math.Min(prec, 37));
            return $"DECIMAL({prec},{scale})";
        }
        if (t == typeof(long)) return "BIGINT";
        if (t == typeof(int)) return "INT";
        if (t == typeof(short)) return "SMALLINT";
        if (t == typeof(byte)) return "TINYINT";
        if (t == typeof(bool)) return "BIT";
        if (t == typeof(double)) return "FLOAT";
        if (t == typeof(float)) return "REAL";
        if (t == typeof(DateTime)) return "DATETIME2(7)";
        if (t == typeof(DateTimeOffset)) return "DATETIMEOFFSET(7)";
        if (t == typeof(TimeSpan)) return "TIME(7)";
        if (t == typeof(Guid)) return "UNIQUEIDENTIFIER";
        if (t == typeof(byte[])) return "VARBINARY(MAX)";

        return "NVARCHAR(MAX)";
    }

    // ----------------------------------------------------------------------------------
    // Sync-log read/write
    // ----------------------------------------------------------------------------------
    private async Task<long> InsertRunningLogAsync(OracleSourceOptions src, int? year, int? month, string triggerType, CancellationToken ct)
    {
        await using var sql = new SqlConnection(_sqlConnString);
        await sql.OpenAsync(ct);
        await using var cmd = sql.CreateCommand();
        cmd.CommandText = @"
INSERT INTO stg.OracleSyncLog (SourceKey, SourceView, TargetTable, [Year], [Month], TriggerType, [Status], StartedAt)
OUTPUT INSERTED.SyncLogId
VALUES (@key, @view, @target, @y, @m, @trig, 'Running', SYSUTCDATETIME());";
        cmd.Parameters.Add(new SqlParameter("@key", src.Key));
        cmd.Parameters.Add(new SqlParameter("@view", src.SourceObject));
        cmd.Parameters.Add(new SqlParameter("@target", $"{src.TargetSchema}.{src.TargetTable}"));
        cmd.Parameters.Add(new SqlParameter("@y", (object?)year ?? DBNull.Value));
        cmd.Parameters.Add(new SqlParameter("@m", (object?)month ?? DBNull.Value));
        cmd.Parameters.Add(new SqlParameter("@trig", triggerType));
        var id = await cmd.ExecuteScalarAsync(ct);
        return Convert.ToInt64(id);
    }

    private async Task CompleteLogAsync(long logId, string status, int rowsRead, int rowsDeleted,
        int rowsInserted, long durationMs, string? error, CancellationToken ct)
    {
        try
        {
            await using var sql = new SqlConnection(_sqlConnString);
            await sql.OpenAsync(ct);
            await using var cmd = sql.CreateCommand();
            cmd.CommandText = @"
UPDATE stg.OracleSyncLog
   SET [Status] = @st, RowsRead = @rr, RowsDeleted = @rd, RowsInserted = @ri,
       CompletedAt = SYSUTCDATETIME(), DurationMs = @ms, ErrorMessage = @err
 WHERE SyncLogId = @id;";
            cmd.Parameters.Add(new SqlParameter("@st", status));
            cmd.Parameters.Add(new SqlParameter("@rr", rowsRead));
            cmd.Parameters.Add(new SqlParameter("@rd", rowsDeleted));
            cmd.Parameters.Add(new SqlParameter("@ri", rowsInserted));
            cmd.Parameters.Add(new SqlParameter("@ms", durationMs));
            cmd.Parameters.Add(new SqlParameter("@err", (object?)error ?? DBNull.Value));
            cmd.Parameters.Add(new SqlParameter("@id", logId));
            await cmd.ExecuteNonQueryAsync(ct);
        }
        catch (Exception ex)
        {
            _log.LogError(ex, "Failed to finalize sync-log row {LogId}.", logId);
        }
    }

    public async Task<IReadOnlyList<OracleSyncLogDto>> GetRecentLogsAsync(int take = 50, CancellationToken ct = default)
    {
        var list = new List<OracleSyncLogDto>();
        await using var sql = new SqlConnection(_sqlConnString);
        await sql.OpenAsync(ct);
        await using var cmd = sql.CreateCommand();
        cmd.CommandText = @"
SELECT TOP (@take) SyncLogId, SourceKey, SourceView, TargetTable, [Year], [Month], TriggerType, [Status],
       RowsRead, RowsDeleted, RowsInserted, StartedAt, CompletedAt, DurationMs, ErrorMessage
  FROM stg.OracleSyncLog
 ORDER BY SyncLogId DESC;";
        cmd.Parameters.Add(new SqlParameter("@take", take));
        await using var r = await cmd.ExecuteReaderAsync(ct);
        while (await r.ReadAsync(ct))
        {
            list.Add(new OracleSyncLogDto(
                r.GetInt64(0), r.GetString(1), r.GetString(2), r.GetString(3),
                r.IsDBNull(4) ? null : r.GetInt32(4),
                r.IsDBNull(5) ? null : r.GetInt32(5),
                r.GetString(6), r.GetString(7), r.GetInt32(8), r.GetInt32(9), r.GetInt32(10),
                r.GetDateTime(11),
                r.IsDBNull(12) ? null : r.GetDateTime(12),
                r.IsDBNull(13) ? null : r.GetInt64(13),
                r.IsDBNull(14) ? null : r.GetString(14)));
        }
        return list;
    }
}
