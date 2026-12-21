-- =============================================================================
-- 28_oracle_sync.sql
-- Monthly Data Synchronization Scheduler — SQL Server side.
--
-- Creates the landing (staging) schema and the synchronization-log table used by
-- the OracleSyncService background scheduler. The month-wise landing table itself
-- (stg.FF_CustMonAnalysisGmv21, or whatever TargetTable is configured) is created
-- AUTOMATICALLY by the service on first run, mirroring the columns and data types
-- of the Oracle source view SAS.V_FF_CUST_MON_ANALYSIS_GMV_21. That keeps the
-- column mapping faithful to the source without hard-coding columns here.
--
-- Idempotent + GO-batched so it can be re-run safely.
-- =============================================================================

-- Landing / staging schema ----------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'stg')
    EXEC(N'CREATE SCHEMA stg AUTHORIZATION dbo;');
GO

-- Synchronization log ----------------------------------------------------------
-- One row per sync execution (scheduled or manual). Drives monitoring of
-- success/failure, record counts, duration and error detail.
IF OBJECT_ID(N'stg.OracleSyncLog', N'U') IS NULL
BEGIN
    CREATE TABLE stg.OracleSyncLog
    (
        SyncLogId     BIGINT IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_OracleSyncLog PRIMARY KEY,
        SourceView    NVARCHAR(256) NOT NULL,
        TargetTable   NVARCHAR(256) NOT NULL,
        [Year]        INT           NOT NULL,
        [Month]       INT           NOT NULL,
        TriggerType   NVARCHAR(20)  NOT NULL,          -- Scheduled | Manual | Startup
        [Status]      NVARCHAR(20)  NOT NULL,          -- Running | Success | Failed
        RowsRead      INT           NOT NULL CONSTRAINT DF_OracleSyncLog_RowsRead     DEFAULT(0),
        RowsDeleted   INT           NOT NULL CONSTRAINT DF_OracleSyncLog_RowsDeleted  DEFAULT(0),
        RowsInserted  INT           NOT NULL CONSTRAINT DF_OracleSyncLog_RowsInserted DEFAULT(0),
        StartedAt     DATETIME2(0)  NOT NULL CONSTRAINT DF_OracleSyncLog_StartedAt    DEFAULT(SYSUTCDATETIME()),
        CompletedAt   DATETIME2(0)  NULL,
        DurationMs    BIGINT        NULL,
        ErrorMessage  NVARCHAR(MAX) NULL
    );

    -- Fast lookup of the latest runs and of a specific month's history.
    CREATE INDEX IX_OracleSyncLog_StartedAt   ON stg.OracleSyncLog (StartedAt DESC);
    CREATE INDEX IX_OracleSyncLog_YearMonth   ON stg.OracleSyncLog ([Year], [Month], StartedAt DESC);
END
GO

PRINT 'stg schema and stg.OracleSyncLog are ready. The month-wise landing table is auto-created by OracleSyncService on first run.';
GO
