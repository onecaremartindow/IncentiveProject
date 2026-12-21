/* ============================================================================
   38_reference_data_governance.sql
   Reference-Data governance for the MDL Incentive Engine:
     (a) schema gaps      — cfg.BrandFamily.IsActive + SourceGrpId; lightweight
                            UpdatedAt/UpdatedBy audit stamps on BU/BrandFamily/Product.
     (b) historical integrity — audit.RunReferenceSnapshot + calc.usp_CaptureRunReferenceSnapshot,
                            called from calc.usp_RunPolicy, so every run permanently records the
                            exact BU / brand-family / product context it used (as TEXT), immune to
                            any later rename / deactivate / re-map of the live cfg reference data.
     (c) future calcs use ACTIVE data — IsActive filters wired into the MDL transform + engine
                            (done in scripts 34/11); this script only adds the schema they rely on.
     (d) maintain from staging — calc.usp_SyncReferenceData_MDL: upsert BUs from stg.Teams and
                            refresh matched product / brand-family names+active+mapping from
                            stg.Products / stg.ProductGroups (staging wins). Never deletes.

   Idempotent + GO-batched. Additive only: existing rows, policies, results untouched.
   Builds on 31_reference_data_mapping.sql (source-link columns + ref.* views).
   ============================================================================ */
USE IncentiveEngine;
SET NOCOUNT ON;
GO

/* ------------------------------------------------------------------ *
 * BATCH 1 — schema gaps (add-if-missing; nullable/defaulted)         *
 * ------------------------------------------------------------------ */
IF COL_LENGTH('cfg.BrandFamily','IsActive') IS NULL
    ALTER TABLE cfg.BrandFamily ADD IsActive BIT NOT NULL CONSTRAINT DF_BrandFamily_IsActive DEFAULT(1);
GO
IF COL_LENGTH('cfg.BrandFamily','SourceGrpId') IS NULL
    ALTER TABLE cfg.BrandFamily ADD SourceGrpId VARCHAR(10) NULL;   -- optional link to stg.ProductGroups.GRPID
GO

/* lightweight per-row audit stamps (who/when last maintained). The authoritative
   change log remains audit.ConfigHistory; these are a convenience denormalisation. */
IF COL_LENGTH('cfg.BusinessUnit','UpdatedAt') IS NULL ALTER TABLE cfg.BusinessUnit ADD UpdatedAt DATETIME2(6) NULL, UpdatedBy NVARCHAR(200) NULL;
GO
IF COL_LENGTH('cfg.BrandFamily','UpdatedAt')  IS NULL ALTER TABLE cfg.BrandFamily  ADD UpdatedAt DATETIME2(6) NULL, UpdatedBy NVARCHAR(200) NULL;
GO
IF COL_LENGTH('cfg.Product','UpdatedAt')      IS NULL ALTER TABLE cfg.Product      ADD UpdatedAt DATETIME2(6) NULL, UpdatedBy NVARCHAR(200) NULL;
GO

/* ------------------------------------------------------------------ *
 * BATCH 2 — per-run reference snapshot (historical-integrity core)   *
 * ------------------------------------------------------------------ */
IF OBJECT_ID('audit.RunReferenceSnapshot') IS NULL
BEGIN
    CREATE TABLE audit.RunReferenceSnapshot (
        SnapshotId  BIGINT IDENTITY(1,1) CONSTRAINT PK_RunRefSnap PRIMARY KEY,
        RunId       INT          NOT NULL,
        EntityType  VARCHAR(20)  NOT NULL,   -- 'BusinessUnit' | 'BrandFamily' | 'Product'
        EntityId    INT          NOT NULL,   -- the cfg id as it was at run time
        Code        VARCHAR(60)  NULL,
        Name        NVARCHAR(400) NULL,
        ParentId    INT          NULL,       -- BU->CompanyId, BrandFamily->BusinessUnitId, Product->BrandFamilyId
        IsFocused   BIT          NULL,
        IsNewLaunch BIT          NULL,
        IsActive    BIT          NULL,
        SourceCode  VARCHAR(20)  NULL,       -- SourceOrgCode / SourceGrpId / SourcePrdId
        CapturedAt  DATETIME2(6) NOT NULL CONSTRAINT DF_RunRefSnap_At DEFAULT SYSUTCDATETIME()
    );
    CREATE INDEX IX_RunRefSnap_Run ON audit.RunReferenceSnapshot(RunId, EntityType);
END
GO

/* Capture (or re-capture, idempotently) the reference context a run used. The run's
   scope = the policy's own BU + every BU whose employees were scored in the run; we
   snapshot all BUs, brand families and products in that scope AS TEXT, so the run stays
   fully self-describing and auditable after the live cfg data is later changed.          */
CREATE OR ALTER PROCEDURE calc.usp_CaptureRunReferenceSnapshot
    @RunId INT
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM audit.RunReferenceSnapshot WHERE RunId = @RunId;

    DECLARE @PolicyVersionId INT, @PolicyBu INT;
    SELECT @PolicyVersionId = PolicyVersionId FROM calc.ExecutionRun WHERE RunId = @RunId;
    SELECT @PolicyBu = pol.BusinessUnitId
    FROM cfg.PolicyVersion pv JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
    WHERE pv.PolicyVersionId = @PolicyVersionId;

    DECLARE @bu TABLE (BusinessUnitId INT PRIMARY KEY);
    INSERT @bu (BusinessUnitId)
    SELECT DISTINCT x.BusinessUnitId FROM (
        SELECT @PolicyBu AS BusinessUnitId WHERE @PolicyBu IS NOT NULL
        UNION
        SELECT DISTINCT e.PrimaryBusinessUnitId
        FROM calc.CalculationResult r
        JOIN calc.Employee e ON e.EmployeeId = r.EmployeeId
        WHERE r.RunId = @RunId AND e.PrimaryBusinessUnitId IS NOT NULL
    ) x;

    INSERT audit.RunReferenceSnapshot (RunId, EntityType, EntityId, Code, Name, ParentId, IsFocused, IsNewLaunch, IsActive, SourceCode)
    SELECT @RunId, 'BusinessUnit', bu.BusinessUnitId, bu.Code, bu.Name, bu.CompanyId, NULL, NULL, bu.IsActive, bu.SourceOrgCode
    FROM cfg.BusinessUnit bu JOIN @bu s ON s.BusinessUnitId = bu.BusinessUnitId;

    INSERT audit.RunReferenceSnapshot (RunId, EntityType, EntityId, Code, Name, ParentId, IsFocused, IsNewLaunch, IsActive, SourceCode)
    SELECT @RunId, 'BrandFamily', bf.BrandFamilyId, bf.Code, bf.Name, bf.BusinessUnitId, bf.IsFocused, NULL, bf.IsActive, bf.SourceGrpId
    FROM cfg.BrandFamily bf JOIN @bu s ON s.BusinessUnitId = bf.BusinessUnitId;

    INSERT audit.RunReferenceSnapshot (RunId, EntityType, EntityId, Code, Name, ParentId, IsFocused, IsNewLaunch, IsActive, SourceCode)
    SELECT @RunId, 'Product', p.ProductId, p.Code, p.Name, p.BrandFamilyId, p.IsFocusedBrand, p.IsNewLaunch, p.IsActive, p.SourcePrdId
    FROM cfg.Product p JOIN @bu s ON s.BusinessUnitId = p.BusinessUnitId;
END
GO

/* ------------------------------------------------------------------ *
 * BATCH 3 — hook the snapshot into the orchestrator                  *
 *   CREATE OR ALTER a copy of usp_RunPolicy identical to script 06   *
 *   plus the snapshot capture right before it marks the run complete.*
 * ------------------------------------------------------------------ */
CREATE OR ALTER PROCEDURE calc.usp_RunPolicy
    @PolicyVersionId INT,
    @PeriodId INT,
    @RunId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CompanyId INT, @PolicyType VARCHAR(30);
    SELECT @CompanyId = pol.CompanyId, @PolicyType = pol.PolicyType
    FROM cfg.PolicyVersion pv JOIN cfg.Policy pol ON pol.PolicyId=pv.PolicyId
    WHERE pv.PolicyVersionId=@PolicyVersionId;

    IF @CompanyId IS NULL
    BEGIN RAISERROR('Unknown PolicyVersionId %d', 16, 1, @PolicyVersionId); RETURN; END

    INSERT INTO calc.ExecutionRun(PolicyVersionId, PeriodId, CompanyId, Status, Notes)
    VALUES (@PolicyVersionId, @PeriodId, @CompanyId, 'Running',
            CONCAT('PolicyType=', @PolicyType));
    SET @RunId = SCOPE_IDENTITY();

    DECLARE @m NVARCHAR(500);
    SET @m = CONCAT('Run ', @RunId, ' | PolicyVersion ', @PolicyVersionId, ' | type ', @PolicyType);
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_START', @Msg=@m;

    DECLARE @EmployeeId INT;
    DECLARE emp CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT e.EmployeeId
        FROM calc.Employee e
        WHERE e.CompanyId=@CompanyId AND e.IsActive=1
          AND EXISTS (SELECT 1 FROM calc.SalesActual sa WHERE sa.EmployeeId=e.EmployeeId AND sa.PeriodId=@PeriodId);
    OPEN emp;
    FETCH NEXT FROM emp INTO @EmployeeId;
    WHILE @@FETCH_STATUS=0
    BEGIN
        BEGIN TRY
            IF @PolicyType='QuarterlyValue'
                EXEC calc.usp_EvaluateMDL_Employee @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
            ELSE IF @PolicyType='PerformanceBonus'
                EXEC calc.usp_EvaluateMDM_Employee @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
            ELSE
            BEGIN
                SET @m=CONCAT('No engine for PolicyType ',@PolicyType);
                EXEC calc.usp_Log @RunId,NULL,'ERROR','DISPATCH',@Msg=@m;
            END
        END TRY
        BEGIN CATCH
            SET @m=CONCAT('Employee ',@EmployeeId,' failed: ',ERROR_MESSAGE());
            EXEC calc.usp_Log @RunId,NULL,'ERROR','EMP_FAIL',@Msg=@m;
        END CATCH
        FETCH NEXT FROM emp INTO @EmployeeId;
    END
    CLOSE emp; DEALLOCATE emp;

    /* preserve the reference-data context this run used (historical integrity) */
    EXEC calc.usp_CaptureRunReferenceSnapshot @RunId;

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

/* ------------------------------------------------------------------ *
 * BATCH 4 — maintain reference data from staging (staging wins)      *
 * ------------------------------------------------------------------ */
CREATE OR ALTER PROCEDURE calc.usp_SyncReferenceData_MDL
    @CompanyCode VARCHAR(20)  = 'MDL',
    @ChangedBy   NVARCHAR(200) = NULL,
    @BuInserted  INT = 0 OUTPUT,
    @BuUpdated   INT = 0 OUTPUT,
    @PrdUpdated  INT = 0 OUTPUT,
    @BfUpdated   INT = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @BuInserted = 0; SET @BuUpdated = 0; SET @PrdUpdated = 0; SET @BfUpdated = 0;

    DECLARE @CompanyId INT, @Cmp VARCHAR(2);
    SELECT @CompanyId = CompanyId, @Cmp = SourceCmpId FROM cfg.Company WHERE Code = @CompanyCode;
    IF @CompanyId IS NULL
    BEGIN RAISERROR('Company ''%s'' not found.', 16, 1, @CompanyCode); RETURN; END
    IF @CompanyCode <> 'MDL'
    BEGIN RAISERROR('usp_SyncReferenceData_MDL is for MDL only (company ''%s'' given).', 16, 1, @CompanyCode); RETURN; END
    IF @ChangedBy IS NULL SET @ChangedBy = SUSER_SNAME();

    DECLARE @now DATETIME2(6) = SYSUTCDATETIME();

    /* --- MDL teams that actually staff the MDL roster (CMPID 02) --- */
    DROP TABLE IF EXISTS #team;
    SELECT DISTINCT LTRIM(RTRIM(t.TEAMID)) AS TeamId, LEFT(t.TEAMNAME,150) AS TeamName
    INTO #team
    FROM stg.Teams t
    WHERE EXISTS (SELECT 1 FROM stg.VFfList v
                  WHERE LTRIM(RTRIM(v.TEAMID)) = LTRIM(RTRIM(t.TEAMID))
                    AND LTRIM(RTRIM(v.CMPID)) = @Cmp);

    /* (1) UPDATE existing BUs (staging wins on Name) matched by SourceOrgCode */
    ;WITH changed AS (
        SELECT bu.BusinessUnitId, bu.Name AS OldName, tm.TeamName AS NewName
        FROM cfg.BusinessUnit bu
        JOIN #team tm ON tm.TeamId = bu.SourceOrgCode
        WHERE bu.CompanyId = @CompanyId AND bu.SourceOrgType = 'TEAM'
          AND bu.Name <> tm.TeamName
    )
    INSERT audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, OldValueJson, NewValueJson)
    SELECT 'BusinessUnit', BusinessUnitId, 'SyncUpdate', @ChangedBy,
           (SELECT OldName AS Name FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT NewName AS Name FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM changed;

    UPDATE bu
       SET bu.Name = tm.TeamName, bu.UpdatedAt = @now, bu.UpdatedBy = @ChangedBy
    FROM cfg.BusinessUnit bu
    JOIN #team tm ON tm.TeamId = bu.SourceOrgCode
    WHERE bu.CompanyId = @CompanyId AND bu.SourceOrgType = 'TEAM' AND bu.Name <> tm.TeamName;
    SET @BuUpdated = @@ROWCOUNT;

    /* (2) INSERT teams not yet represented by a cfg BU (new master rows) */
    DECLARE @newbu TABLE (BusinessUnitId INT, Code VARCHAR(30), Name NVARCHAR(150), TeamId VARCHAR(10));
    INSERT cfg.BusinessUnit (CompanyId, Code, Name, IsActive, SourceOrgType, SourceOrgCode, UpdatedAt, UpdatedBy)
    OUTPUT inserted.BusinessUnitId, inserted.Code, inserted.Name, inserted.SourceOrgCode INTO @newbu
    SELECT @CompanyId, LEFT('TEAM'+tm.TeamId,30), tm.TeamName, 1, 'TEAM', tm.TeamId, @now, @ChangedBy
    FROM #team tm
    WHERE NOT EXISTS (SELECT 1 FROM cfg.BusinessUnit bu
                      WHERE bu.CompanyId = @CompanyId AND bu.SourceOrgType = 'TEAM'
                        AND bu.SourceOrgCode = tm.TeamId);
    SET @BuInserted = @@ROWCOUNT;

    INSERT audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, NewValueJson)
    SELECT 'BusinessUnit', BusinessUnitId, 'SyncInsert', @ChangedBy,
           (SELECT Code, Name, TeamId AS SourceOrgCode FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM @newbu;

    /* (3) REFRESH matched products (staging wins on Name + IsActive) by SourcePrdId.
           No structural inserts / brand-family reassignment (product<->BU is curated). */
    ;WITH pm AS (
        SELECT p.ProductId, p.Name AS OldName, p.IsActive AS OldActive,
               LEFT(sp.PRD,400) AS NewName,
               CAST(CASE WHEN sp.ACTIVE='Y' THEN 1 ELSE 0 END AS BIT) AS NewActive
        FROM cfg.Product p
        JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId AND bu.CompanyId = @CompanyId
        JOIN stg.Products sp ON LTRIM(RTRIM(sp.PRDID)) = p.SourcePrdId
        WHERE p.SourcePrdId IS NOT NULL
          AND (p.Name <> LEFT(sp.PRD,400) OR p.IsActive <> CAST(CASE WHEN sp.ACTIVE='Y' THEN 1 ELSE 0 END AS BIT))
    )
    INSERT audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, OldValueJson, NewValueJson)
    SELECT 'Product', ProductId, 'SyncUpdate', @ChangedBy,
           (SELECT OldName AS Name, OldActive AS IsActive FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT NewName AS Name, NewActive AS IsActive FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM pm;

    UPDATE p
       SET p.Name = LEFT(sp.PRD,400),
           p.IsActive = CAST(CASE WHEN sp.ACTIVE='Y' THEN 1 ELSE 0 END AS BIT),
           p.UpdatedAt = @now, p.UpdatedBy = @ChangedBy
    FROM cfg.Product p
    JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId AND bu.CompanyId = @CompanyId
    JOIN stg.Products sp ON LTRIM(RTRIM(sp.PRDID)) = p.SourcePrdId
    WHERE p.SourcePrdId IS NOT NULL
      AND (p.Name <> LEFT(sp.PRD,400) OR p.IsActive <> CAST(CASE WHEN sp.ACTIVE='Y' THEN 1 ELSE 0 END AS BIT));
    SET @PrdUpdated = @@ROWCOUNT;

    /* (4) REFRESH matched brand families (staging wins on Name) by SourceGrpId */
    UPDATE bf
       SET bf.Name = LEFT(g.GRP,300), bf.UpdatedAt = @now, bf.UpdatedBy = @ChangedBy
    FROM cfg.BrandFamily bf
    JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = bf.BusinessUnitId AND bu.CompanyId = @CompanyId
    JOIN stg.ProductGroups g ON LTRIM(RTRIM(g.GRPID)) = bf.SourceGrpId
    WHERE bf.SourceGrpId IS NOT NULL AND bf.Name <> LEFT(g.GRP,300);
    SET @BfUpdated = @@ROWCOUNT;

    PRINT CONCAT('usp_SyncReferenceData_MDL [', @CompanyCode, ']: BU +', @BuInserted, ' / ~', @BuUpdated,
                 ' updated; products ~', @PrdUpdated, ' refreshed; brand families ~', @BfUpdated, ' refreshed.');
END
GO

PRINT '38_reference_data_governance.sql applied.';
GO
