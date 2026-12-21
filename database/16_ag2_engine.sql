/*====================================================================================
  16_ag2_engine.sql  -  AG2Monthly evaluator (MDL Avengers-2 product-wise monthly)
  ------------------------------------------------------------------------------------
  Source: "02. AG2 Monthly Incentive May'26.xlsx" (sheet "Product Wise AG2").

  GENERIC, multi-product per-pack incentive.  The sheet lists several products side by
  side (DOWMOXI, NAPROSYN, ESOMAX CAPSULES 20/40, ORZIT TABLETS 250/500, ORZIT SUSPENSION
  15/30 ml, ...).  For EACH product the employee earns a per-pack PKR rate on the packs
  they sold; the rate is chosen by their VALUE achievement band (sales value / target
  value, rounded to the nearest whole percent) AND their designation (TM / FM / SM-HOS):

        incentive(product) = ROUND( packs sold x perPackRate , 0 )
        employee total     = SUM over all products

  Each product is one AchievementBandPerPack component bound to a ProductId, with its own
  slab table in cfg.Slab (QualifierKey = role-group / role code, band = LowerBound/UpperBound
  on the rounded achievement %, 110%+ row IsTopSlab=1, OutputValue = PKR per pack).  A
  product whose lowest band starts at 96% (the ORZIT suspensions) simply has no 90-95 row,
  so below 96% pays zero.  Everything is config-driven - adding a product = adding a
  component + slab table, no code change.

  PLUS the Musidin Brand "team unit-ladder earning" (the sheet's J/K/L "TM Earning" block):
  a TeamUnitLadderEarning component rolls a per-employee Sales Unit up a PKR/unit ladder and
  pays each level a share (TM 70% of own, FM 20% of their TMs, SM/HOS 10% of all TMs beneath).
  Added on top of the product-wise incentive it reproduces the sheet's grand "Total Incentive".
  (The SFE clause remains a documented rule, applied in SFE review, not in this total.)
====================================================================================*/
USE IncentiveEngine;
GO

/*------------------------------------------------------------------------------------
  Musidin Brand "team unit-ladder earning" input (the sheet's J/K/L block).
  Per employee for a period: SalesUnit (column J) and the direct manager (TM->FM->SM/HOS).
  A TM earns a PKR/unit rate off a units ladder on their own Sales Unit; supervisors earn
  a share of the TMs beneath them.  Isolated table so no shared/EF-mapped table changes.
------------------------------------------------------------------------------------*/
IF OBJECT_ID('calc.Ag2TeamUnit') IS NULL
BEGIN
    CREATE TABLE calc.Ag2TeamUnit(
        PeriodId          INT           NOT NULL,
        EmployeeId        INT           NOT NULL,
        SalesUnit         DECIMAL(18,2) NOT NULL CONSTRAINT DF_Ag2TeamUnit_SU DEFAULT(0),
        ManagerEmployeeId INT           NULL,
        CONSTRAINT PK_Ag2TeamUnit PRIMARY KEY (PeriodId, EmployeeId),
        CONSTRAINT FK_Ag2TeamUnit_Emp  FOREIGN KEY (EmployeeId)        REFERENCES calc.Employee(EmployeeId),
        CONSTRAINT FK_Ag2TeamUnit_Mgr  FOREIGN KEY (ManagerEmployeeId) REFERENCES calc.Employee(EmployeeId),
        CONSTRAINT FK_Ag2TeamUnit_Per  FOREIGN KEY (PeriodId)          REFERENCES cfg.Period(PeriodId)
    );
END
GO

IF OBJECT_ID('calc.usp_EvaluateMDL_AG2') IS NOT NULL DROP PROCEDURE calc.usp_EvaluateMDL_AG2;
GO
CREATE PROCEDURE calc.usp_EvaluateMDL_AG2
    @RunId INT, @PolicyVersionId INT, @PeriodId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @rgCode VARCHAR(30), @roleCode VARCHAR(30), @empName NVARCHAR(150);
    SELECT @rgCode = rg.Code, @roleCode = r.Code, @empName = e.Name
    FROM calc.Employee e
    JOIN cfg.Role r       ON r.RoleId = e.RoleId
    JOIN cfg.RoleGroup rg ON rg.RoleGroupId = r.RoleGroupId
    WHERE e.EmployeeId = @EmployeeId;

    -- overall value achievement across all AG2 products (for the result header / display)
    DECLARE @ovTgt DECIMAL(18,2), @ovAct DECIMAL(18,2), @ovPct DECIMAL(9,2);
    SELECT @ovTgt = SUM(sa.TargetValue), @ovAct = SUM(sa.ActualValue)
    FROM calc.SalesActual sa
    JOIN cfg.PolicyComponent c ON c.ProductId = sa.ProductId
         AND c.PolicyVersionId = @PolicyVersionId AND c.ComponentType = 'AchievementBandPerPack' AND c.IsActive = 1
    WHERE sa.EmployeeId = @EmployeeId AND sa.PeriodId = @PeriodId;
    SET @ovPct = CASE WHEN ISNULL(@ovTgt,0) = 0 THEN 0 ELSE 100.0 * @ovAct / @ovTgt END;

    INSERT calc.CalculationResult(RunId, EmployeeId, IsEligible, PortfolioAchievementPct, PerPackIncentive, TotalIncentive)
    VALUES (@RunId, @EmployeeId, 1, @ovPct, 0, 0);
    DECLARE @ResultId INT = SCOPE_IDENTITY();

    DECLARE @total DECIMAL(18,2) = 0;
    DECLARE @compId INT, @prodId INT, @ssId INT, @prodName NVARCHAR(200);
    DECLARE @units DECIMAL(18,4), @tgt DECIMAL(18,2), @act DECIMAL(18,2),
            @ach DECIMAL(12,4), @achR INT, @rate DECIMAL(18,4), @line DECIMAL(18,2);

    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.ComponentId, c.ProductId, ss.SlabSetId, p.Name
        FROM cfg.PolicyComponent c
        JOIN cfg.SlabSet ss ON ss.ComponentId = c.ComponentId
        JOIN cfg.Product  p ON p.ProductId    = c.ProductId
        WHERE c.PolicyVersionId = @PolicyVersionId
          AND c.ComponentType = 'AchievementBandPerPack' AND c.IsActive = 1
        ORDER BY c.SequenceNo, c.ComponentId;
    OPEN cur;
    FETCH NEXT FROM cur INTO @compId, @prodId, @ssId, @prodName;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT @units = SUM(ActualUnits), @tgt = SUM(TargetValue), @act = SUM(ActualValue)
        FROM calc.SalesActual
        WHERE EmployeeId = @EmployeeId AND PeriodId = @PeriodId AND ProductId = @prodId;

        IF ISNULL(@units,0) <> 0 OR ISNULL(@act,0) <> 0 OR ISNULL(@tgt,0) <> 0
        BEGIN
            SET @ach  = CASE WHEN ISNULL(@tgt,0) = 0 THEN 0 ELSE 100.0 * @act / @tgt END;
            SET @achR = CONVERT(INT, ROUND(@ach, 0));   -- band on the rounded whole-percent
            SET @rate = (
                SELECT TOP 1 s.OutputValue
                FROM cfg.Slab s
                WHERE s.SlabSetId = @ssId AND s.QualifierKey IN (@roleCode, @rgCode)
                  AND s.LowerBound <= @achR AND (@achR <= s.UpperBound OR s.IsTopSlab = 1)
                ORDER BY s.LowerBound DESC);
            SET @line = ROUND(ISNULL(@rate,0) * ISNULL(@units,0), 0);   -- sheet rounds each product line

            INSERT calc.CalculationResultDetail(ResultId, ComponentId, ProductId, LineType, MetricValue,
                    SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
            VALUES (@ResultId, @compId, @prodId, 'PerPack', @achR,
                    CONCAT(@prodName, N' [', @rgCode, N'] @ ', @achR, N'%'),
                    @units, ISNULL(@rate,0), @line,
                    CONCAT(N'units ', @units, N' x ', ISNULL(@rate,0), N'/pack (value ach ', @ach, N'% rounded ', @achR, N'%)'));

            SET @total += @line;
        END
        FETCH NEXT FROM cur INTO @compId, @prodId, @ssId, @prodName;
    END
    CLOSE cur; DEALLOCATE cur;

    /*---- Musidin Brand team unit-ladder earning (sheet J/K/L "TM Earning" block) ----
      Each TM earns SalesUnit x laddered PKR/unit rate (ladder slabs QualifierKey='LADDER');
      the employee is paid a share of the base by designation (share slabs keyed by role
      group: TM keeps 70% of own, FM gets 20% of their TMs, SM/HOS gets 10% of all TMs in
      their span).  Reproduces the sheet's "TM to HOS Earning" (column L) that is added into
      its grand "Total Incentive".  Config-driven: ladder + shares live in cfg.Slab.          */
    DECLARE @teamLine DECIMAL(18,2) = 0;
    DECLARE @tlComp INT, @tlSs INT;
    SELECT @tlComp = c.ComponentId, @tlSs = ss.SlabSetId
    FROM cfg.PolicyComponent c
    JOIN cfg.SlabSet ss ON ss.ComponentId = c.ComponentId
    WHERE c.PolicyVersionId = @PolicyVersionId AND c.ComponentType = 'TeamUnitLadderEarning' AND c.IsActive = 1;

    IF @tlComp IS NOT NULL
    BEGIN
        -- share rows are keyed by role group (QualifierKey = TM / FM / SM_HOS); the units
        -- ladder rows are keyed 'LADDER', so matching the role group selects just the share.
        DECLARE @share DECIMAL(9,4) =
            (SELECT OutputValue FROM cfg.Slab WHERE SlabSetId = @tlSs AND QualifierKey = @rgCode);
        DECLARE @baseK DECIMAL(18,4) = 0;

        IF @rgCode = 'TM'
        BEGIN
            DECLARE @su DECIMAL(18,2) =
                (SELECT SalesUnit FROM calc.Ag2TeamUnit WHERE PeriodId = @PeriodId AND EmployeeId = @EmployeeId);
            SET @baseK = ISNULL(@su,0) * ISNULL((
                SELECT TOP 1 s.OutputValue FROM cfg.Slab s
                WHERE s.SlabSetId = @tlSs AND s.QualifierKey = 'LADDER'
                  AND s.LowerBound <= @su AND (@su <= s.UpperBound OR s.IsTopSlab = 1)
                ORDER BY s.LowerBound DESC), 0);
        END
        ELSE IF @rgCode = 'FM'
        BEGIN
            SELECT @baseK = ISNULL(SUM(tu.SalesUnit * ISNULL(rate.OutputValue,0)), 0)
            FROM calc.Ag2TeamUnit tu
            OUTER APPLY (
                SELECT TOP 1 s.OutputValue FROM cfg.Slab s
                WHERE s.SlabSetId = @tlSs AND s.QualifierKey = 'LADDER'
                  AND s.LowerBound <= tu.SalesUnit AND (tu.SalesUnit <= s.UpperBound OR s.IsTopSlab = 1)
                ORDER BY s.LowerBound DESC) rate
            WHERE tu.PeriodId = @PeriodId AND tu.ManagerEmployeeId = @EmployeeId;
        END
        ELSE  -- SM_HOS: all TMs whose FM reports to this supervisor (two levels down)
        BEGIN
            SELECT @baseK = ISNULL(SUM(tu.SalesUnit * ISNULL(rate.OutputValue,0)), 0)
            FROM calc.Ag2TeamUnit tu
            JOIN calc.Ag2TeamUnit fm ON fm.PeriodId = tu.PeriodId AND fm.EmployeeId = tu.ManagerEmployeeId
            OUTER APPLY (
                SELECT TOP 1 s.OutputValue FROM cfg.Slab s
                WHERE s.SlabSetId = @tlSs AND s.QualifierKey = 'LADDER'
                  AND s.LowerBound <= tu.SalesUnit AND (tu.SalesUnit <= s.UpperBound OR s.IsTopSlab = 1)
                ORDER BY s.LowerBound DESC) rate
            WHERE tu.PeriodId = @PeriodId AND fm.ManagerEmployeeId = @EmployeeId;
        END

        SET @teamLine = ROUND(ISNULL(@baseK,0) * ISNULL(@share,0), 0);

        INSERT calc.CalculationResultDetail(ResultId, ComponentId, ProductId, LineType, MetricValue,
                SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
        VALUES (@ResultId, @tlComp, NULL, 'TeamUnit', @baseK,
                CONCAT(N'Musidin Brand [', @rgCode, N'] @ ', CONVERT(DECIMAL(5,2), ISNULL(@share,0)*100), N'%'),
                @baseK, ISNULL(@share,0), @teamLine,
                CONCAT(N'team unit-ladder base ', @baseK, N' x ', CONVERT(DECIMAL(5,2), ISNULL(@share,0)*100), N'% share'));
    END

    UPDATE calc.CalculationResult
        SET PerPackIncentive = @total, TotalIncentive = @total + @teamLine
        WHERE ResultId = @ResultId;

    DECLARE @m NVARCHAR(500) =
        CONCAT(N'AG2 ', @empName, N' [', @rgCode, N'] overall value ach=', @ovPct, N'% | products=', @total, N' | Musidin=', @teamLine);
    EXEC calc.usp_Log @RunId, @ResultId, 'INFO', 'AG2_DONE', @Msg = @m;
END
GO

/*---- dispatch: add the AG2Monthly branch (keeping the existing three engines) ----*/
IF OBJECT_ID('calc.usp_RunPolicy') IS NOT NULL DROP PROCEDURE calc.usp_RunPolicy;
GO
CREATE PROCEDURE calc.usp_RunPolicy
    @PolicyVersionId INT,
    @PeriodId INT,
    @RunId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CompanyId INT, @PolicyType VARCHAR(30);
    SELECT @CompanyId = pol.CompanyId, @PolicyType = pol.PolicyType
    FROM cfg.PolicyVersion pv JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
    WHERE pv.PolicyVersionId = @PolicyVersionId;

    IF @CompanyId IS NULL
    BEGIN RAISERROR('Unknown PolicyVersionId %d', 16, 1, @PolicyVersionId); RETURN; END

    INSERT INTO calc.ExecutionRun(PolicyVersionId, PeriodId, CompanyId, Status, Notes)
    VALUES (@PolicyVersionId, @PeriodId, @CompanyId, 'Running', CONCAT('PolicyType=', @PolicyType));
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

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

PRINT '16_ag2_engine.sql applied.';
GO
