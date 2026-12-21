/*====================================================================================
  27_sfe_coverage_deduction.sql
  ------------------------------------------------------------------------------------
  Models the SFE / COVERAGE clause as a configurable DEDUCTION rule, on top of the
  gross -> disqualification -> payroll -> net pipeline.

  In the source sheet the "Total Incentive" (FA) is the raw per-product incentive REDUCED
  by an SFE/coverage adjustment (header 'SFE Clause', driven by Call Average / Coverage).
  That reduction is not cleanly derivable from coverage alone, so it is carried as a
  per-employee, per-period figure (calc.EmployeeSfe) - exactly like payroll - and applied
  only when the policy configures the clause:

        RuleType='Deduction', MetricCode='SfeCoverage'   (editable in the Policy Builder)

  Final sequence:  Net Payable = Gross - Disqualification - SFE/Coverage - Payroll
  (each deduction capped at the running remainder, so Net is never negative).

  Idempotent, GO-batched. Supersedes calc.usp_RunPolicy from script 26.
====================================================================================*/
USE IncentiveEngine;
GO

/*--------------------------------------------- schema: SFE column + per-emp table ------*/
IF COL_LENGTH('calc.CalculationResult','SfeDeduction') IS NULL
    ALTER TABLE calc.CalculationResult
        ADD SfeDeduction DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Sfe DEFAULT(0);
GO
IF OBJECT_ID('calc.EmployeeSfe') IS NULL
BEGIN
    CREATE TABLE calc.EmployeeSfe
    (
        EmployeeSfeId INT IDENTITY(1,1) CONSTRAINT PK_EmpSfe PRIMARY KEY,
        EmployeeId  INT NOT NULL CONSTRAINT FK_EmpSfe_Emp    REFERENCES calc.Employee(EmployeeId),
        PeriodId    INT NOT NULL CONSTRAINT FK_EmpSfe_Period REFERENCES cfg.Period(PeriodId),
        SfeDeduction DECIMAL(18,2) NOT NULL CONSTRAINT DF_EmpSfe_Amt DEFAULT(0),
        Coverage    DECIMAL(9,4) NULL,       -- coverage % (sheet col FE), for transparency
        CallAverage DECIMAL(9,4) NULL,       -- total call average (sheet col FD)
        Notes       NVARCHAR(200) NULL,
        CreatedBy   NVARCHAR(100) NOT NULL CONSTRAINT DF_EmpSfe_By DEFAULT(SUSER_SNAME()),
        CreatedAt   DATETIME2(0)  NOT NULL CONSTRAINT DF_EmpSfe_At DEFAULT(SYSUTCDATETIME()),
        CONSTRAINT UQ_EmpSfe UNIQUE (EmployeeId, PeriodId)
    );
    PRINT ' created calc.EmployeeSfe';
END
ELSE PRINT ' calc.EmployeeSfe already exists';
GO

/*----------------- orchestrator: gross -> disqualification -> SFE -> payroll -> net -----*/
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
                    ' | period ', @PeriodId);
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

    ;WITH fired AS (
        SELECT d.EmployeeId, d.MetricCode, d.Reason, d.Priority,
               ROW_NUMBER() OVER (PARTITION BY d.EmployeeId ORDER BY d.Priority, d.MetricCode) AS rn
        FROM calc.fn_Disqualified(@PolicyVersionId, @PeriodId) d
    )
    INSERT calc.CalculationResultDetail
        (ResultId, ComponentId, ProductId, LineType, MetricValue, SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
    SELECT cr.ResultId, NULL, NULL, 'Disqualification', NULL, f.MetricCode,
           cr.GrossIncentive, 1, CASE WHEN f.rn = 1 THEN -cr.GrossIncentive ELSE 0 END, f.Reason
    FROM calc.CalculationResult cr
    JOIN fired f ON f.EmployeeId = cr.EmployeeId
    WHERE cr.RunId = @RunId;

    -- STEP 3: SFE / COVERAGE deduction (configurable clause), capped at the post-disqualification remainder.
    DECLARE @hasSfe BIT = CASE WHEN EXISTS (SELECT 1 FROM cfg.RuleDef
                                            WHERE PolicyVersionId=@PolicyVersionId
                                              AND RuleType='Deduction' AND MetricCode='SfeCoverage')
                               THEN 1 ELSE 0 END;
    IF @hasSfe = 1
    BEGIN
        UPDATE cr
            SET cr.SfeDeduction =
                CASE WHEN ISNULL(sfe.SfeDeduction,0) > (cr.GrossIncentive - cr.DisqualificationAmount)
                     THEN (cr.GrossIncentive - cr.DisqualificationAmount)
                     ELSE ISNULL(sfe.SfeDeduction,0) END
        FROM calc.CalculationResult cr
        LEFT JOIN calc.EmployeeSfe sfe ON sfe.EmployeeId = cr.EmployeeId AND sfe.PeriodId = @PeriodId
        WHERE cr.RunId = @RunId;

        INSERT calc.CalculationResultDetail
            (ResultId, ComponentId, ProductId, LineType, MetricValue, SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
        SELECT cr.ResultId, NULL, NULL, 'Sfe', sfe.Coverage, 'SfeCoverage',
               (cr.GrossIncentive - cr.DisqualificationAmount), 1, -cr.SfeDeduction,
               ISNULL(sfe.Notes, N'SFE/coverage deduction')
        FROM calc.CalculationResult cr
        LEFT JOIN calc.EmployeeSfe sfe ON sfe.EmployeeId = cr.EmployeeId AND sfe.PeriodId = @PeriodId
        WHERE cr.RunId = @RunId AND cr.SfeDeduction > 0;
    END

    -- STEP 4: PAYROLL deduction, capped at the remainder after disqualification + SFE.
    UPDATE cr
        SET cr.PayrollDeduction =
            CASE WHEN ISNULL(ep.PayrollAmount, 0) > (cr.GrossIncentive - cr.DisqualificationAmount - cr.SfeDeduction)
                 THEN (cr.GrossIncentive - cr.DisqualificationAmount - cr.SfeDeduction)
                 ELSE ISNULL(ep.PayrollAmount, 0) END
    FROM calc.CalculationResult cr
    LEFT JOIN calc.EmployeePayroll ep ON ep.EmployeeId = cr.EmployeeId AND ep.PeriodId = @PeriodId
    WHERE cr.RunId = @RunId;

    INSERT calc.CalculationResultDetail
        (ResultId, ComponentId, ProductId, LineType, MetricValue, SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
    SELECT cr.ResultId, NULL, NULL, 'Payroll', NULL, 'PayrollDeduction',
           (cr.GrossIncentive - cr.DisqualificationAmount - cr.SfeDeduction), 1, -cr.PayrollDeduction,
           CONCAT(N'Payroll deduction applied: ', CONVERT(VARCHAR(20), cr.PayrollDeduction))
    FROM calc.CalculationResult cr
    WHERE cr.RunId = @RunId AND cr.PayrollDeduction > 0;

    -- STEP 5: NET PAYABLE = Gross - Disqualification - SFE/Coverage - Payroll.
    UPDATE calc.CalculationResult
        SET TotalIncentive = GrossIncentive - DisqualificationAmount - SfeDeduction - PayrollDeduction
        WHERE RunId = @RunId;

    DECLARE @nDisq INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND DisqualificationAmount > 0);
    DECLARE @nSfe  INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND SfeDeduction > 0);
    DECLARE @nPay  INT = (SELECT COUNT(*) FROM calc.CalculationResult WHERE RunId=@RunId AND PayrollDeduction > 0);
    SET @m = CONCAT(@nDisq, ' disqualified; ', @nSfe, ' SFE-reduced; ', @nPay,
                    ' payroll-deducted. Net = Gross - Disqualification - SFE - Payroll.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'NET_DONE', @Msg=@m;

    IF NOT EXISTS (SELECT 1 FROM calc.CalculationResult WHERE RunId=@RunId)
    BEGIN
        SET @m = CONCAT('No employees with sales in period ', @PeriodId, ' - nothing to calculate.');
        EXEC calc.usp_Log @RunId, NULL, 'WARN', 'NO_DATA', @Msg=@m;
    END

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

/*------------------- seed the SfeCoverage deduction rule into every company-1 policy ----*/
DECLARE @sins TABLE (RuleId INT, PolicyVersionId INT);
INSERT INTO cfg.RuleDef
    (PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator,
     ThresholdNumeric, ThresholdText, Effect, SequenceNo, Description, ParamsJson)
OUTPUT inserted.RuleId, inserted.PolicyVersionId INTO @sins
SELECT pv.PolicyVersionId, NULL, 'Deduction', 'Employee', 'SfeCoverage', '=',
       NULL, NULL, 'DeductAmount', 6,
       N'SFE / coverage clause: deduct the per-employee SFE/coverage amount (calc.EmployeeSfe, based on call average & coverage) from the incentive before payout.', NULL
FROM cfg.PolicyVersion pv
JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
WHERE pol.CompanyId = 1
  AND NOT EXISTS (SELECT 1 FROM cfg.RuleDef r
                  WHERE r.PolicyVersionId = pv.PolicyVersionId AND r.MetricCode = 'SfeCoverage');

INSERT INTO audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, ChangedAt, NewValueJson)
SELECT 'RuleDef', s.RuleId, 'Create', 'admin (seed SfeCoverage deduction rule, script 27)', SYSUTCDATETIME(),
       CONCAT('{"PolicyVersionId":', s.PolicyVersionId, ',"MetricCode":"SfeCoverage"}')
FROM @sins s;

DECLARE @ns INT = (SELECT COUNT(*) FROM @sins);
PRINT CONCAT('27_sfe_coverage_deduction.sql applied. SfeCoverage rules inserted: ', @ns);
GO
