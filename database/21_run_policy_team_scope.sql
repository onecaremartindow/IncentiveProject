/*====================================================================================
  21_run_policy_team_scope.sql  -  Scope a run to the selected policy's TEAM + PERIOD
  ------------------------------------------------------------------------------------
  Before: calc.usp_RunPolicy looped EVERY active employee of the policy's COMPANY that
  had sales in the chosen period.  For a single-team policy (every 2026 cookbook policy
  carries cfg.Policy.BusinessUnitId) that pulled in employees from other teams and wrote
  zero-value result rows against them.

  After: the employee cursor is additionally restricted to the policy's business unit
  (calc.Employee.PrimaryBusinessUnitId = cfg.Policy.BusinessUnitId).  When a policy has
  no BusinessUnitId (legacy company-wide policies, e.g. MDL-QTR-2026) the behaviour is
  unchanged - it still runs company-wide.  Period scoping was already correct (every
  engine reads calc.SalesActual filtered by @PeriodId); this only adds the team filter.

  Idempotent: re-creates calc.usp_RunPolicy.  All four dispatch branches are preserved.
====================================================================================*/
USE IncentiveEngine;
GO

IF OBJECT_ID('calc.usp_RunPolicy') IS NOT NULL DROP PROCEDURE calc.usp_RunPolicy;
GO
CREATE PROCEDURE calc.usp_RunPolicy
    @PolicyVersionId INT,
    @PeriodId INT,
    @RunId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CompanyId INT, @PolicyType VARCHAR(30), @BusinessUnitId INT, @BUCode VARCHAR(30);
    SELECT @CompanyId = pol.CompanyId, @PolicyType = pol.PolicyType, @BusinessUnitId = pol.BusinessUnitId
    FROM cfg.PolicyVersion pv JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
    WHERE pv.PolicyVersionId = @PolicyVersionId;

    IF @CompanyId IS NULL
    BEGIN RAISERROR('Unknown PolicyVersionId %d', 16, 1, @PolicyVersionId); RETURN; END

    SELECT @BUCode = Code FROM cfg.BusinessUnit WHERE BusinessUnitId = @BusinessUnitId;

    INSERT INTO calc.ExecutionRun(PolicyVersionId, PeriodId, CompanyId, Status, Notes)
    VALUES (@PolicyVersionId, @PeriodId, @CompanyId, 'Running',
            CONCAT('PolicyType=', @PolicyType,
                   CASE WHEN @BusinessUnitId IS NULL THEN '; Scope=Company'
                        ELSE CONCAT('; Team=', ISNULL(@BUCode, CONVERT(VARCHAR(12),@BusinessUnitId))) END));
    SET @RunId = SCOPE_IDENTITY();

    DECLARE @m NVARCHAR(500);
    SET @m = CONCAT('Run ', @RunId, ' | PolicyVersion ', @PolicyVersionId, ' | type ', @PolicyType,
                    ' | period ', @PeriodId, ' | ',
                    CASE WHEN @BusinessUnitId IS NULL THEN 'company-wide'
                         ELSE CONCAT('team ', ISNULL(@BUCode, CONVERT(VARCHAR(12),@BusinessUnitId))) END);
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_START', @Msg=@m;

    -- Active employees of the policy's company, RESTRICTED TO THE POLICY'S TEAM when the
    -- policy is team-scoped, that have sales in the selected period.
    DECLARE @EmployeeId INT;
    DECLARE emp CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT e.EmployeeId
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND e.IsActive = 1
          AND (@BusinessUnitId IS NULL OR e.PrimaryBusinessUnitId = @BusinessUnitId)
          AND EXISTS (SELECT 1 FROM calc.SalesActual sa
                      WHERE sa.EmployeeId = e.EmployeeId AND sa.PeriodId = @PeriodId);
    OPEN emp;
    FETCH NEXT FROM emp INTO @EmployeeId;
    WHILE @@FETCH_STATUS=0
    BEGIN
        BEGIN TRY
            IF @PolicyType='QuarterlyValue'
                EXEC calc.usp_EvaluateMDL_Employee @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
            ELSE IF @PolicyType='PerformanceBonus'
                EXEC calc.usp_EvaluateMDM_Employee @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
            ELSE IF @PolicyType='MonthlyPerPack'
                EXEC calc.usp_EvaluateMDL_Knights @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
            ELSE IF @PolicyType='AG2Monthly'
                EXEC calc.usp_EvaluateMDL_AG2 @RunId,@PolicyVersionId,@PeriodId,@EmployeeId;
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

    -- Surface the common "nothing ran" case (team has no employees/sales for the period).
    IF NOT EXISTS (SELECT 1 FROM calc.CalculationResult WHERE RunId=@RunId)
    BEGIN
        SET @m = CONCAT('No employees with sales in period ', @PeriodId,
                        CASE WHEN @BusinessUnitId IS NULL THEN '' ELSE CONCAT(' for team ', ISNULL(@BUCode,'')) END,
                        ' - nothing to calculate. Load this team''s employees and monthly sales first.');
        EXEC calc.usp_Log @RunId, NULL, 'WARN', 'NO_DATA', @Msg=@m;
    END

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

PRINT '21_run_policy_team_scope.sql applied.';
GO
