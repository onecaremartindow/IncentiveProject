/*====================================================================================
  23_disqualification_framework.sql
  ------------------------------------------------------------------------------------
  Centralised, data-driven DISQUALIFICATION mechanism for every MDL policy, built from
  the cookbook sheet "Disqualifications (All Teams)".

  Pieces:
   1. calc.EmployeeDisqualification  - a per-employee, per-period MANUAL override used
      for the judgment calls on the sheet (False reporting / stock dumping / fake orders;
      Management decision / sole discretion). An admin flags an employee with a typed
      reason; no code change is needed to add a case.
   2. calc.fn_Disqualified(@PolicyVersionId,@PeriodId) - ONE reusable evaluator that
      reads the policy's configured cfg.RuleDef (RuleType='Disqualification' /
      'ObservationMonth') and returns every employee who fails any rule, with the reason.
      Each branch is guarded by EXISTS(rule with that MetricCode), so removing a rule in
      the Policy Builder removes the behaviour - no code change.
   3. calc.usp_RunPolicy - re-created to call the evaluator ONCE per run and, for each
      disqualified employee, write a zeroed CalculationResult (IsEligible=0 + reason) and
      skip the engine. This covers ALL four policy engines from a single place, and keeps
      the team+period scoping added in script 21.

  Supported MetricCodes (all declarative, configured per policy in the Policy Builder):
    LeftDuringMonth            monthly   - left the company during the month.
    LeftDuringQuarter          quarterly - left before completing the quarter + observation month.
    JoinedAfterCutoff          both      - joined after the Nth (default 10th) of the (last) month -> no eligible month.
    ManualDisqualification     both      - admin flagged the employee (malpractice / management decision).
    FollowUpVsPrevQtrAvgPct    quarterly - maintenance/observation month sales < threshold% of prior-quarter average.

  Idempotent, GO-batched (apply with scratchpad dbexecgo.cs).
====================================================================================*/
USE IncentiveEngine;
GO

/*------------------------------------------------- 1. manual override table --------*/
IF OBJECT_ID('calc.EmployeeDisqualification') IS NULL
BEGIN
    CREATE TABLE calc.EmployeeDisqualification
    (
        EmployeeDisqualificationId INT IDENTITY(1,1) CONSTRAINT PK_EmpDisq PRIMARY KEY,
        EmployeeId  INT NOT NULL CONSTRAINT FK_EmpDisq_Emp    REFERENCES calc.Employee(EmployeeId),
        PeriodId    INT NOT NULL CONSTRAINT FK_EmpDisq_Period REFERENCES cfg.Period(PeriodId),
        Reason      NVARCHAR(300) NOT NULL,
        Category    VARCHAR(40) NULL,            -- 'Malpractice' | 'ManagementDecision' | 'Other'
        CreatedBy   NVARCHAR(100) NOT NULL CONSTRAINT DF_EmpDisq_By DEFAULT(SUSER_SNAME()),
        CreatedAt   DATETIME2(0)  NOT NULL CONSTRAINT DF_EmpDisq_At DEFAULT(SYSUTCDATETIME()),
        CONSTRAINT UQ_EmpDisq UNIQUE (EmployeeId, PeriodId)
    );
    PRINT ' created calc.EmployeeDisqualification';
END
ELSE PRINT ' calc.EmployeeDisqualification already exists';
GO

/*------------------------------------------- 2. the central rule evaluator ----------*/
IF OBJECT_ID('calc.fn_Disqualified') IS NOT NULL DROP FUNCTION calc.fn_Disqualified;
GO
CREATE FUNCTION calc.fn_Disqualified(@PolicyVersionId INT, @PeriodId INT)
RETURNS @r TABLE (EmployeeId INT, Reason NVARCHAR(300), Priority INT)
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
    IF EXISTS (SELECT 1 FROM cfg.RuleDef
               WHERE PolicyVersionId = @PolicyVersionId AND RuleType = 'Disqualification'
                 AND MetricCode = 'ManualDisqualification')
        INSERT @r (EmployeeId, Reason, Priority)
        SELECT ed.EmployeeId,
               CONCAT(N'Disqualified by management (', ISNULL(ed.Category, N'Other'), N'): ', ed.Reason), 1
        FROM calc.EmployeeDisqualification ed
        JOIN calc.Employee e ON e.EmployeeId = ed.EmployeeId
        WHERE ed.PeriodId = @PeriodId
          AND e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU);

    /* 2a) Resignation - QUARTERLY: must complete the quarter AND the observation month.
           Left on/after the last day of the observation month -> still eligible. */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef
               WHERE PolicyVersionId = @PolicyVersionId AND RuleType = 'Disqualification'
                 AND MetricCode = 'LeftDuringQuarter')
        INSERT @r (EmployeeId, Reason, Priority)
        SELECT e.EmployeeId,
               CONCAT(N'Resigned before completing the quarter/observation month (',
                      CONVERT(VARCHAR(10), e.LeftDate, 120), N').'), 2
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.LeftDate IS NOT NULL
          AND e.LeftDate >= @pStart
          AND e.LeftDate < COALESCE(@obsEnd, DATEADD(DAY, 1, @pEnd));   -- on/after obs-end = eligible

    /* 2b) Resignation - MONTHLY: left during the month -> not eligible. */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef
               WHERE PolicyVersionId = @PolicyVersionId AND RuleType = 'Disqualification'
                 AND MetricCode = 'LeftDuringMonth')
        INSERT @r (EmployeeId, Reason, Priority)
        SELECT e.EmployeeId,
               CONCAT(N'Left the company during the month (',
                      CONVERT(VARCHAR(10), e.LeftDate, 120), N').'), 2
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.LeftDate IS NOT NULL AND e.LeftDate BETWEEN @pStart AND @pEnd;

    /* 3) New employee joined after the cut-off day of the (last) month of the period
          -> zero eligible months -> no incentive. Cut-off day from the rule threshold
          (default 10 = "joined on or before the 10th counts that month"). */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef
               WHERE PolicyVersionId = @PolicyVersionId AND RuleType = 'Disqualification'
                 AND MetricCode = 'JoinedAfterCutoff')
    BEGIN
        DECLARE @cut INT = ISNULL((SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
                                   WHERE PolicyVersionId = @PolicyVersionId
                                     AND MetricCode = 'JoinedAfterCutoff'), 10);
        DECLARE @ref DATE = CASE WHEN @pType = 'Quarter' THEN @pEnd ELSE @pStart END;
        DECLARE @cutDate DATE = DATEFROMPARTS(YEAR(@ref), MONTH(@ref), @cut);
        INSERT @r (EmployeeId, Reason, Priority)
        SELECT e.EmployeeId,
               CONCAT(N'Joined after the cut-off (', CONVERT(VARCHAR(10), e.JoinDate, 120),
                      N'); no eligible month in the period.'), 3
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.JoinDate IS NOT NULL AND e.JoinDate > @cutDate;
    END

    /* 4) Maintenance / observation month: follow-up month value must be >= threshold%
          of the preceding quarter's average monthly value (institutional sales excluded).
          Only evaluated for a quarterly period that has an observation month configured
          and when both the observation-month and prior-quarter periods + data exist. */
    IF @pType = 'Quarter' AND @obsStart IS NOT NULL
       AND EXISTS (SELECT 1 FROM cfg.RuleDef
                   WHERE PolicyVersionId = @PolicyVersionId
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
            INSERT @r (EmployeeId, Reason, Priority)
            SELECT e.EmployeeId,
                   CONCAT(N'Maintenance month sales below ', CONVERT(VARCHAR(12), @thr),
                          N'% of the preceding quarter average.'), 4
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
PRINT ' created calc.fn_Disqualified';
GO

/*------------------------------ 3. orchestrator: apply the gate for every engine ----*/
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

    -- Pre-compute the disqualified set for this policy+period ONCE (one reason per employee,
    -- lowest Priority = most definitive). Empty when the policy configures no disqualification rules.
    SELECT z.EmployeeId, z.Reason
    INTO #disq
    FROM (SELECT EmployeeId, Reason,
                 ROW_NUMBER() OVER (PARTITION BY EmployeeId ORDER BY Priority) AS rn
          FROM calc.fn_Disqualified(@PolicyVersionId, @PeriodId)) z
    WHERE z.rn = 1;

    DECLARE @nDisq INT = (SELECT COUNT(*) FROM #disq);
    IF @nDisq > 0
    BEGIN
        SET @m = CONCAT(@nDisq, ' employee(s) disqualified by configured rules before calculation.');
        EXEC calc.usp_Log @RunId, NULL, 'INFO', 'DISQUAL_SET', @Msg=@m;
    END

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
        DECLARE @dqReason NVARCHAR(300) = (SELECT Reason FROM #disq WHERE EmployeeId = @EmployeeId);
        IF @dqReason IS NOT NULL
        BEGIN
            -- Centralised disqualification: record a zeroed, ineligible result and skip the engine.
            INSERT calc.CalculationResult(RunId, EmployeeId, IsEligible, IneligibleReason)
            VALUES (@RunId, @EmployeeId, 0, @dqReason);
            DECLARE @dqRid INT = SCOPE_IDENTITY();
            EXEC calc.usp_Log @RunId, @dqRid, 'WARN', 'DISQUAL', @Msg=@dqReason;
        END
        ELSE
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
        END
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

    DROP TABLE #disq;
END
GO

PRINT '23_disqualification_framework.sql applied.';
GO
