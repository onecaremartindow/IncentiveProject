-- =============================================================================
-- 29_oracle_sync_multisource.sql
-- Extends the sync log for multiple Oracle data sources.
--   * Adds SourceKey (which configured source the run belongs to).
--   * Makes Year/Month nullable (Full-snapshot sources have no period; Yearly has no month).
-- Landing tables for each source are auto-created by OracleSyncService on first run.
-- Idempotent + GO-batched.
-- =============================================================================

IF OBJECT_ID(N'stg.OracleSyncLog', N'U') IS NULL
BEGIN
    RAISERROR('stg.OracleSyncLog does not exist — run 28_oracle_sync.sql first.', 16, 1);
    RETURN;
END
GO

-- SourceKey column (default 'gmv' back-fills the original single-source rows) ----
IF COL_LENGTH(N'stg.OracleSyncLog', N'SourceKey') IS NULL
    ALTER TABLE stg.OracleSyncLog
        ADD SourceKey NVARCHAR(64) NOT NULL
            CONSTRAINT DF_OracleSyncLog_SourceKey DEFAULT(N'gmv');
GO

-- Year/Month become nullable (Full/Yearly sources) --------------------------------
-- Drop the period index first (it depends on these columns), then re-create it.
IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_OracleSyncLog_YearMonth'
           AND object_id = OBJECT_ID(N'stg.OracleSyncLog'))
    DROP INDEX IX_OracleSyncLog_YearMonth ON stg.OracleSyncLog;
GO

ALTER TABLE stg.OracleSyncLog ALTER COLUMN [Year]  INT NULL;
GO
ALTER TABLE stg.OracleSyncLog ALTER COLUMN [Month] INT NULL;
GO

CREATE INDEX IX_OracleSyncLog_YearMonth ON stg.OracleSyncLog ([Year], [Month], StartedAt DESC);
GO

-- Index by source for per-source monitoring.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_OracleSyncLog_SourceKey'
              AND object_id = OBJECT_ID(N'stg.OracleSyncLog'))
    CREATE INDEX IX_OracleSyncLog_SourceKey ON stg.OracleSyncLog (SourceKey, StartedAt DESC);
GO

PRINT 'stg.OracleSyncLog extended for multi-source sync (SourceKey added; Year/Month nullable).';
GO
