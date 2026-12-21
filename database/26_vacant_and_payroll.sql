/*====================================================================================
  26_vacant_and_payroll.sql
  ------------------------------------------------------------------------------------
  Adds two cookbook/payroll requirements on top of the gross->disqualification->net model:

   A) VACANT TERRITORIES. The source sheet lists territories with no incumbent
      (name 'Vacant'). They still generate a gross incentive but it is NOT payable.
      - calc.Employee gets IsVacant + Territory so a vacant territory is imported as its
        own record (one per territory).
      - A new disqualification MetricCode 'VacantTerritory' (highest priority) disqualifies
        any IsVacant=1 record: its gross is computed, then fully deducted -> Net 0.

   B) PAYROLL DEDUCTION. A per-employee, per-period payroll amount that is deducted from
      the incentive AFTER disqualification:
            Net Payable = Gross - Disqualification Amount - Payroll Deduction
      - calc.EmployeePayroll holds the amounts (admin-entered / imported); defaults to none.
      - calc.CalculationResult gets PayrollDeduction (shown separately).
      - The payroll deduction is capped at the post-disqualification remainder so Net is
        never negative, and a 'Payroll' breakdown line is written.

  Idempotent, GO-batched. Supersedes calc.fn_Disqualified / calc.usp_RunPolicy from script 25.
====================================================================================*/
USE IncentiveEngine;
GO

/*----------------------------------------------- A) schema: vacant + payroll ----------*/
IF COL_LENGTH('calc.Employee','IsVacant') IS NULL
    ALTER TABLE calc.Employee ADD IsVacant BIT NOT NULL CONSTRAINT DF_Emp_Vacant DEFAULT(0);
GO
IF COL_LENGTH('calc.Employee','Territory') IS NULL
    ALTER TABLE calc.Employee ADD Territory NVARCHAR(80) NULL;
GO
IF COL_LENGTH('calc.CalculationResult','PayrollDeduction') IS NULL
    ALTER TABLE calc.CalculationResult
        ADD PayrollDeduction DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Payroll DEFAULT(0);
GO
IF OBJECT_ID('calc.EmployeePayroll') IS NULL
BEGIN
    CREATE TABLE calc.EmployeePayroll
    (
        EmployeePayrollId INT IDENTITY(1,1) CONSTRAINT PK_EmpPayroll PRIMARY KEY,
        EmployeeId  INT NOT NULL CONSTRAINT FK_EmpPayroll_Emp    REFERENCES calc.Employee(EmployeeId),
        PeriodId    INT NOT NULL CONSTRAINT FK_EmpPayroll_Period REFERENCES cfg.Period(PeriodId),
        PayrollAmount DECIMAL(18,2) NOT NULL CONSTRAINT DF_EmpPayroll_Amt DEFAULT(0),
        Notes       NVARCHAR(200) NULL,
        CreatedBy   NVARCHAR(100) NOT NULL CONSTRAINT DF_EmpPayroll_By DEFAULT(SUSER_SNAME()),
        CreatedAt   DATETIME2(0)  NOT NULL CONSTRAINT DF_EmpPayroll_At DEFAULT(SYSUTCDATETIME()),
        CONSTRAINT UQ_EmpPayroll UNIQUE (EmployeeId, PeriodId)
    );
    PRINT ' created calc.EmployeePayroll';
END
ELSE PRINT ' calc.EmployeePayroll already exists';
GO

/*------------------------------- B) evaluator: add the VacantTerritory branch ----------*/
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

    /* 0) VACANT TERRITORY - no incumbent, incentive not payable (highest priority) */
    IF EXISTS (SELECT 1 FROM cfg.RuleDef WHERE PolicyVersionId = @PolicyVersionId
               AND RuleType = 'Disqualification' AND MetricCode = 'VacantTerritory')
        INSERT @r (EmployeeId, MetricCode, Reason, Effect, Priority)
        SELECT e.EmployeeId, 'VacantTerritory',
               CONCAT(N'Vacant territory (', ISNULL(NULLIF(e.Territory, N''), N'no incumbent'),
                      N'); incentive not payable.'), 'DisqualifyAll', 0
        FROM calc.Employee e
        WHERE e.CompanyId = @CompanyId AND (@BU IS NULL OR e.PrimaryBusinessUnitId = @BU)
          AND e.IsVacant = 1;

    /* 1) MANUAL override - malpractice / management decision */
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

    /* 2a) Resignation - QUARTERLY */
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

    /* 2b) Resignation - MONTHLY */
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
PRINT ' re-created calc.fn_Disqualified (+VacantTerritory)';
GO

/*----------------- C) orchestrator: gross -> disqualification -> payroll -> net --------*/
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

    -- STEP 1: GROSS. Run the engine for EVERY in-scope employee (incl. vacant territories).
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

    -- Record the engine total as GROSS for every result in this run.
    UPDATE calc.CalculationResult SET GrossIncentive = TotalIncentive WHERE RunId = @RunId;

    -- STEP 2: DISQUALIFICATION AMOUNT (all configured rules are DisqualifyAll => full gross).
    ;WITH fired AS (
        SELECT d.EmployeeId, d.MetricCode, d.Reason, d.Priority,
               ROW_NUMBER() OVER (PARTITION BY d.EmployeeId ORDER BY d.Priority, d.MetricCode) AS rn
        FROM calc.fn_Disqualified(@PolicyVersionId, @PeriodId) d
    )
    UPDATE cr
        SET cr.DisqualificationAmount = cr.GrossIncentive,
            cr.IsEligible             = 0,
            cr.IneligibleReason       = f.Reason
    FROM calc.CalculationResult cr
    JOIN fired f ON f.EmployeeId = cr.EmployeeId AND f.rn = 1
    WHERE cr.RunId = @RunId;

    -- Per-rule disqualification breakdown lines.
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

    -- STEP 3: PAYROLL DEDUCTION, capped at the post-disqualification remainder (Net >= 0).
    UPDATE cr
        SET cr.PayrollDeduction =
            CASE WHEN ISNULL(ep.PayrollAmount, 0) > (cr.GrossIncentive - cr.DisqualificationAmount)
                 THEN (cr.GrossIncentive - cr.DisqualificationAmount)
                 ELSE ISNULL(ep.PayrollAmount, 0) END
    FROM calc.CalculationResult cr
    LEFT JOIN calc.EmployeePayroll ep ON ep.EmployeeId = cr.EmployeeId AND ep.PeriodId = @PeriodId
    WHERE cr.RunId = @RunId;

    INSERT calc.CalculationResultDetail
        (ResultId, ComponentId, ProductId, LineType, MetricValue, SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
    SELECT cr.ResultId, NULL, NULL, 'Payroll', NULL, 'PayrollDeduction',
           (cr.GrossIncentive - cr.DisqualificationAmount), 1, -cr.PayrollDeduction,
           CONCAT(N'Payroll deduction applied: ', CONVERT(VARCHAR(20), cr.PayrollDeduction))
    FROM calc.CalculationResult cr
    WHERE cr.RunId = @RunId AND cr.PayrollDeduction > 0;

    -- STEP 4: NET PAYABLE = Gross - Disqualification - Payroll.
    UPDATE calc.CalculationResult
        SET TotalIncentive = GrossIncentive - DisqualificationAmount - PayrollDeduction
        WHERE RunId = @RunId;

    DECLARE @nDisq INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND DisqualificationAmount > 0);
    DECLARE @nPay  INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND PayrollDeduction > 0);
    SET @m = CONCAT(@nDisq, ' disqualified; ', @nPay, ' with a payroll deduction. Net = Gross - Disqualification - Payroll.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'NET_DONE', @Msg=@m;

    IF NOT EXISTS (SELECT 1 FROM calc.CalculationResult WHERE RunId=@RunId)
    BEGIN
        SET @m = CONCAT('No employees with sales in period ', @PeriodId,
                        CASE WHEN @BusinessUnitId IS NULL THEN '' ELSE CONCAT(' for team ', ISNULL(@BUCode,'')) END,
                        ' - nothing to calculate.');
        EXEC calc.usp_Log @RunId, NULL, 'WARN', 'NO_DATA', @Msg=@m;
    END

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

/*------------------- D) seed the VacantTerritory rule into every company-1 policy -------*/
DECLARE @vins TABLE (RuleId INT, PolicyVersionId INT);
INSERT INTO cfg.RuleDef
    (PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator,
     ThresholdNumeric, ThresholdText, Effect, SequenceNo, Description, ParamsJson)
OUTPUT inserted.RuleId, inserted.PolicyVersionId INTO @vins
SELECT pv.PolicyVersionId, NULL, 'Disqualification', 'Employee', 'VacantTerritory', '=',
       1, NULL, 'DisqualifyAll', 5,
       N'Vacant territory (no incumbent): any incentive it generates is disqualified and not payable.', NULL
FROM cfg.PolicyVersion pv
JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
WHERE pol.CompanyId = 1
  AND NOT EXISTS (SELECT 1 FROM cfg.RuleDef r
                  WHERE r.PolicyVersionId = pv.PolicyVersionId AND r.MetricCode = 'VacantTerritory');

INSERT INTO audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, ChangedAt, NewValueJson)
SELECT 'RuleDef', v.RuleId, 'Create', 'admin (seed VacantTerritory rule, script 26)', SYSUTCDATETIME(),
       CONCAT('{"PolicyVersionId":', v.PolicyVersionId, ',"MetricCode":"VacantTerritory"}')
FROM @vins v;

DECLARE @nv INT = (SELECT COUNT(*) FROM @vins);
PRINT CONCAT('26_vacant_and_payroll.sql applied. VacantTerritory rules inserted: ', @nv);
GO
