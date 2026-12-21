/*====================================================================================
  25_gross_net_disqualification.sql
  ------------------------------------------------------------------------------------
  Expresses the payout as a SEQUENCE instead of a binary skip:

        Gross Incentive         = full calc from components / slabs / qualification
        Disqualification Amount = deduction produced by the applicable disqualification rules
        Net Payable             = Gross - Disqualification Amount

  calc.CalculationResult now stores GrossIncentive and DisqualificationAmount as separate
  figures; TotalIncentive keeps its meaning = NET payable (what the dashboard/report pay).

  How it works:
   - The engine evaluators (MDL script 11, AG2 script 22) no longer short-circuit on
     resignation; they always compute the FULL GROSS (their qualification/eligibility
     gates still apply, because an unqualified employee's gross IS zero by policy).
   - calc.fn_Disqualified returns every (employee, rule) hit with its MetricCode + reason.
   - calc.usp_RunPolicy runs the engine for everyone, then in a set-based POST-PASS:
       GrossIncentive = engine total; for each disqualified employee the deduction is the
       full gross (all seeded rules are DisqualifyAll), Net = Gross - deduction, and a
       'Disqualification' breakdown line is written per applied rule showing its deduction.

  Depends on scripts 11 and 22 having been re-applied with their internal left-blocks
  removed (done in this change set). Idempotent, GO-batched.
====================================================================================*/
USE IncentiveEngine;
GO

/*------------------------------------------- 1. result columns: Gross + Disqualification */
IF COL_LENGTH('calc.CalculationResult','GrossIncentive') IS NULL
    ALTER TABLE calc.CalculationResult
        ADD GrossIncentive DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Gross DEFAULT(0);
GO
IF COL_LENGTH('calc.CalculationResult','DisqualificationAmount') IS NULL
    ALTER TABLE calc.CalculationResult
        ADD DisqualificationAmount DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Disq DEFAULT(0);
GO
-- Backfill historical rows: before this change TotalIncentive already was the (net) payout,
-- so gross = total and deduction = 0 for anything already recorded.
UPDATE calc.CalculationResult
    SET GrossIncentive = TotalIncentive
    WHERE GrossIncentive = 0 AND TotalIncentive <> 0;
GO

/*------------------------------- 2. evaluator: return MetricCode + Effect for breakdown ---*/
IF OBJECT_ID('calc.fn_Disqualified') IS NOT NULL DROP FUNCTION calc.fn_Disqualified;
GO
CREATE FUNCTION calc.fn_Disqualified(@PolicyVersionId INT, @PeriodId INT)
RETURNS @r TABLE (EmployeeId INT, MetricCode VARCHAR(60), Reason NVARCHAR(300), Effect VARCHAR(30), Priority INT)
AS
BEGIN
    DECLARE @CompanyId INT, @BU INT, @Freq VARCHAR(20);
    SELECT @CompanyId = pol.CompanyId, @BU = pol.BusinessUnitId, @Freq = pol.Frequency
    FROM cfg.PolicyVersion pv JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
    WHERE pv.PolicyVersionId = @PolicyVersionId;

    DECLARE @pStart DATE, @pEnd DATE, @pType VARCHAR(20), @obsStart DATE, @obsEnd DATE;
    SELECT @pStart = StartDate, @pEnd = EndDate, @pType = PeriodType,
           @obsStart = FollowUpMonthStart, @obsEnd = FollowUpMonthEnd
    FROM cfg.Period WHERE PeriodId = @PeriodId;

    IF @CompanyId IS NULL OR @pStart IS NULL RETURN;

    /* 1) MANUAL override - malpractice / management decision (highest priority) */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
               AND RuleType = 'Disqualification' AND MetricCode = 'ManualDisqualification')
        INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
        SELECT ed.EmployeeId, 'ManualDisqualification',
               CONCAT(N'Disqualified by management (', ISNULL(ed.Category, N'Other'), N'): ', ed.Reason),
               'DisqualifyAll', 1
        FROM calc.EmployeeDisqualification ed
        JOIN calc.Employee e ON e.EmployeeId = ed.EmployeeId
        WHERE ed.PeriodId = @PeriodId
          AND e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU);

    /* 2a) Resignation - QUARTERLY: must complete the quarter AND the observation month */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
               AND RuleType = 'Disqualification' AND MetricCode = 'LeftDuringQuarter')
        INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
        SELECT e.EmployeeId, 'LeftDuringQuarter',
               CONCAT(N'Resigned before completing the quarter/observation month (',
                      CONVERT(VARCHAR(10), e.LeftDate, 120), N').'), 'DisqualifyAll', 2
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.LeftDate IS NOT NULL
          AND e.LeftDate >= @pStart
          AND e.LeftDate < COALESCE(@obsEnd, DATEADD(DAY, 1, @pEnd));

    /* 2b) Resignation - MONTHLY: left during the month */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
               AND RuleType = 'Disqualification' AND MetricCode = 'LeftDuringMonth')
        INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
        SELECT e.EmployeeId, 'LeftDuringMonth',
               CONCAT(N'Left the company during the month (',
                      CONVERT(VARCHAR(10), e.LeftDate, 120), N').'), 'DisqualifyAll', 2
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.LeftDate IS NOT NULL AND e.LeftDate BETWEEN @pStart AND @pEnd;

    /* 3) Joined after the cut-off day of the (last) month of the period */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
               AND RuleType = 'Disqualification' AND MetricCode = 'JoinedAfterCutoff')
    BEGIN
        DECLARE @cut INT = ISNULL((SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
                                   WHERE PolicyVersionId = @PolicyVersionId AND MetricCode = 'JoinedAfterCutoff'), 10);
        DECLARE @ref DATE = CASE WHEN @pType = 'Quarter' THEN @pEnd ELSE @pStart END;
        DECLARE @cutDate DATE = DATEFROMPARTS(YEAR(@ref), MONTH(@ref), @cut);
        INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
        SELECT e.EmployeeId, 'JoinedAfterCutoff',
               CONCAT(N'Joined after the cut-off (', CONVERT(VARCHAR(10), e.JoinDate, 120),
                      N'); no eligible month in the period.'), 'DisqualifyAll', 3
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.JoinDate IS NOT NULL AND e.JoinDate > @cutDate;
    END

    /* 4) Maintenance / observation month below threshold% of prior-quarter average */
    IF @pType = 'Quarter' AND @obsStart IS NOT NULL
       AND EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
                   AND MetricCode IN ('FollowUpVsPrevQtrAvgPct', 'MaintenanceMonthSales'))
    BEGIN
        DECLARE @thr DECIMAL(9,2) = ISNULL((SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
                                            WHERE PolicyVersionId = @PolicyVersionId
                                              AND MetricCode IN ('FollowUpVsPrevQtrAvgPct','MaintenanceMonthSales')), 90);
        DECLARE @obsPeriod INT = (SELECT TOP 1 PeriodId FROM cfg.Period
                                  WHERE CompanyId = @CompanyId AND PeriodType = 'Month' AND StartDate = @obsStart);
        DECLARE @prevQtr INT = (SELECT TOP 1 PeriodId FROM cfg.Period
                                WHERE CompanyId = @CompanyId AND PeriodType = 'Quarter'
                                  AND EndDate = DATEADD(DAY, -1, @pStart));
        IF @obsPeriod IS NOT NULL AND @prevQtr IS NOT NULL
            INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
            SELECT e.EmployeeId, 'FollowUpVsPrevQtrAvgPct',
                   CONCAT(N'Maintenance month sales below ', CONVERT(VARCHAR(12), @thr),
                          N'% of the preceding quarter average.'), 'DisqualifyAll', 4
            FROM calc.Employee e
            CROSS APPLY (
                SELECT obs = ISNULL(SUM(CASE WHEN sa.PeriodId = @obsPeriod AND sa.IsInstituteSale = 0 THEN sa.ActualValue END), 0),
                       pq  = ISNULL(SUM(CASE WHEN sa.PeriodId = @prevQtr  AND sa.IsInstituteSale = 0 THEN sa.ActualValue END), 0)
                FROM calc.SalesActual sa
                WHERE sa.EmployeeId = e.EmployeeId AND sa.PeriodId IN (@obsPeriod, @prevQtr)
            ) x
            WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
              AND x.pq > 0 AND x.obs < (@thr / 100.0) * (x.pq / 3.0);
    END

    RETURN;
END
GO
PRINT ' re-created calc.fn_Disqualified (+MetricCode/Effect)';
GO

/*------------------------ 3. orchestrator: gross calc, then disqualification deduction ----*/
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

    -- ============ STEP 1: GROSS. Run the engine for EVERY in-scope employee ============
    -- (team + period scope from script 21). The engine computes the full gross incentive;
    -- disqualification is NOT applied here anymore.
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

    -- Record the engine total as the GROSS figure for every result in this run.
    UPDATE calc.CalculationResult SET GrossIncentive = TotalIncentive WHERE RunId = @RunId;

    -- ============ STEP 2 & 3: DISQUALIFICATION AMOUNT, then NET = GROSS - DISQUALIFICATION ==
    -- All configured disqualification rules are DisqualifyAll, so a disqualified employee's
    -- deduction is the full gross and Net becomes 0. (Model supports partial later.)
    ;WITH fired AS (
        SELECT d.EmployeeId, d.MetricCode, d.Reason, d.Priority,
               ROW_NUMBER() OVER (PARTITION BY d.EmployeeId ORDER BY d.Priority, d.MetricCode) AS rn
        FROM calc.fn_Disqualified(@PolicyVersionId, @PeriodId) d
    )
    UPDATE cr
        SET cr.DisqualificationAmount = cr.GrossIncentive,
            cr.TotalIncentive         = 0,            -- Net = Gross - full deduction
            cr.IsEligible             = 0,
            cr.IneligibleReason       = f.Reason
    FROM calc.CalculationResult cr
    JOIN fired f ON f.EmployeeId = cr.EmployeeId AND f.rn = 1
    WHERE cr.RunId = @RunId;

    -- Per-rule breakdown lines: the primary (top-priority) rule carries the full deduction;
    -- any additional rules that also fired are listed with 0 extra (payout already removed).
    ;WITH fired AS (
        SELECT d.EmployeeId, d.MetricCode, d.Reason, d.Priority,
               ROW_NUMBER() OVER (PARTITION BY d.EmployeeId ORDER BY d.Priority, d.MetricCode) AS rn
        FROM calc.fn_Disqualified(@PolicyVersionId, @PeriodId) d
    )
    INSERT calc.CalculationResultDetail
        (ResultId, ComponentId, ProductId, LineType, MetricValue, SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
    SELECT cr.ResultId, NULL, NULL, 'Disqualification', NULL, f.MetricCode,
           cr.GrossIncentive, 1,
           CASE WHEN f.rn = 1 THEN -cr.GrossIncentive ELSE 0 END,
           f.Reason
    FROM calc.CalculationResult cr
    JOIN fired f ON f.EmployeeId = cr.EmployeeId
    WHERE cr.RunId = @RunId;

    DECLARE @nDisq INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND DisqualificationAmount > 0);
    IF @nDisq > 0
    BEGIN
        SET @m = CONCAT(@nDisq, ' employee(s) had a disqualification deduction (Net = Gross - deduction).');
        EXEC calc.usp_Log @RunId, NULL, 'INFO', 'DISQUAL', @Msg=@m;
    END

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

PRINT '25_gross_net_disqualification.sql applied.';
GO
