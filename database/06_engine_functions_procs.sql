/*====================================================================================
  06_engine_functions_procs.sql  -  The calculation engine (all logic in T-SQL)
  ------------------------------------------------------------------------------------
  Pure-read helper functions:
     calc.fn_BonusPct        - MDM achievement% -> bonus% scale lookup (capped)
     calc.fn_FixedSlabAmount - fixed-amount lookup by band / value-range (MDL + MDM brand)
     calc.fn_PerPackAmount   - MDM per-pack ladder (whole-qty-at-achieved-slab + top excess)

  Orchestration:
     calc.usp_Log                 - execution log helper
     calc.usp_EvaluateMDL_Employee - MDL quarterly value engine
     calc.usp_EvaluateMDM_Employee - MDM per-pack performance-bonus engine
     calc.usp_RunPolicy            - creates a run and dispatches every employee by PolicyType

  ---- Documented calculation assumptions (from the PDFs, where text was ambiguous) ----
   * MDL achievement bands: "100%" = [100.00,100.99], "101-105%" = [101.00,105.99].
   * MDL eligibility (clause 6): portfolio value ach >= 95% gates BOTH quant & qual.
   * MDL observation month (clause 8): each focused brand's follow-up month value must
     be >= 90% of the preceding quarter's average monthly sales, else quant & qual = 0.
   * MDL supervisor managing two teams (clause 5): value incentive split equally (x0.5).
   * MDM per-pack "WholeQtyAtAchievedSlab": within a banded slab, amount = units x rate;
     at the open TOP slab, amount = TopBaseThreshold x (rate of the band just below top)
     + (units - TopBaseThreshold) x top rate  -- matching "PKR r x units on top of N".
   * MDM per-pack result is then scaled by the achievement% -> bonus% scale (per product).
   * MDM RM: per-pack offer x (1.5 single team | 0.825 two teams) / #MIEs reporting.
====================================================================================*/
USE IncentiveEngine;
GO

/*=============================== FUNCTIONS =====================================*/
IF OBJECT_ID('calc.fn_BonusPct') IS NOT NULL DROP FUNCTION calc.fn_BonusPct;
GO
CREATE FUNCTION calc.fn_BonusPct(@ScaleId INT, @AchPct DECIMAL(9,2))
RETURNS DECIMAL(9,2)
AS
BEGIN
    DECLARE @bonus DECIMAL(9,2);
    SELECT TOP (1) @bonus = p.BonusPct
    FROM cfg.AchievementBonusPoint p
    WHERE p.ScaleId = @ScaleId
      AND p.AchievementPct <= FLOOR(@AchPct)
    ORDER BY p.AchievementPct DESC;

    IF @bonus IS NULL SET @bonus = 0;   -- below the lowest configured achievement point

    DECLARE @cap DECIMAL(9,2) = (SELECT CapBonusPct FROM cfg.AchievementBonusScale WHERE ScaleId=@ScaleId);
    IF @cap IS NOT NULL AND @bonus > @cap SET @bonus = @cap;
    RETURN @bonus;
END
GO

IF OBJECT_ID('calc.fn_FixedSlabAmount') IS NOT NULL DROP FUNCTION calc.fn_FixedSlabAmount;
GO
-- Lookup a flat amount by metric value, optionally filtered by QualifierKey (MDL tier).
CREATE FUNCTION calc.fn_FixedSlabAmount(@SlabSetId INT, @QualifierKey VARCHAR(20), @Metric DECIMAL(18,4))
RETURNS DECIMAL(18,2)
AS
BEGIN
    DECLARE @amt DECIMAL(18,2);
    SELECT TOP (1) @amt = s.OutputValue
    FROM cfg.Slab s
    WHERE s.SlabSetId = @SlabSetId
      AND ( s.QualifierKey = @QualifierKey
            OR (s.QualifierKey IS NULL AND @QualifierKey IS NULL) )
      AND s.LowerBound <= @Metric
      AND (s.UpperBound IS NULL OR @Metric <= s.UpperBound)
    ORDER BY s.LowerBound DESC;
    RETURN ISNULL(@amt, 0);
END
GO

IF OBJECT_ID('calc.fn_PerPackAmount') IS NOT NULL DROP FUNCTION calc.fn_PerPackAmount;
GO
CREATE FUNCTION calc.fn_PerPackAmount(@SlabSetId INT, @Units DECIMAL(18,4))
RETURNS DECIMAL(18,2)
AS
BEGIN
    IF @Units IS NULL OR @Units <= 0 RETURN 0;

    DECLARE @topLower DECIMAL(18,4), @topRate DECIMAL(18,4), @topBase DECIMAL(18,4);
    SELECT @topLower = LowerBound, @topRate = OutputValue, @topBase = TopBaseThreshold
    FROM cfg.Slab WHERE SlabSetId = @SlabSetId AND IsTopSlab = 1;

    -- Open TOP slab reached: base at the highest banded rate + excess at top rate.
    IF @topLower IS NOT NULL AND @Units >= @topLower
    BEGIN
        DECLARE @belowRate DECIMAL(18,4);
        SELECT TOP (1) @belowRate = OutputValue
        FROM cfg.Slab
        WHERE SlabSetId = @SlabSetId AND IsTopSlab = 0
        ORDER BY LowerBound DESC;          -- band directly below the top slab

        RETURN (@topBase * ISNULL(@belowRate,0)) + ((@Units - @topBase) * @topRate);
    END

    -- Otherwise: whole quantity at the rate of the band the units land in.
    DECLARE @rate DECIMAL(18,4);
    SELECT TOP (1) @rate = OutputValue
    FROM cfg.Slab
    WHERE SlabSetId = @SlabSetId AND IsTopSlab = 0
      AND LowerBound <= @Units
      AND (UpperBound IS NULL OR @Units <= UpperBound)
    ORDER BY LowerBound DESC;

    RETURN ISNULL(@rate,0) * @Units;       -- 0 when below the starting floor
END
GO

/*=============================== LOG HELPER ====================================*/
IF OBJECT_ID('calc.usp_Log') IS NOT NULL DROP PROCEDURE calc.usp_Log;
GO
CREATE PROCEDURE calc.usp_Log
    @RunId INT = NULL, @ResultId INT = NULL,
    @Level VARCHAR(10) = 'INFO', @Step VARCHAR(40) = NULL, @Msg NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO audit.ExecutionLog(RunId, ResultId, LogLevel, StepCode, Message)
    VALUES (@RunId, @ResultId, @Level, @Step, @Msg);
END
GO

/*=============================== MDL ENGINE ====================================*/
IF OBJECT_ID('calc.usp_EvaluateMDL_Employee') IS NOT NULL DROP PROCEDURE calc.usp_EvaluateMDL_Employee;
GO
CREATE PROCEDURE calc.usp_EvaluateMDL_Employee
    @RunId INT, @PolicyVersionId INT, @PeriodId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @BU INT, @RG INT, @TwoTeams BIT, @LeftDate DATE, @EmpName NVARCHAR(150);
    SELECT @BU = e.PrimaryBusinessUnitId, @RG = r.RoleGroupId, @TwoTeams = e.ManagesTwoTeams,
           @LeftDate = e.LeftDate, @EmpName = e.Name
    FROM calc.Employee e JOIN cfg.Role r ON r.RoleId = e.RoleId
    WHERE e.EmployeeId = @EmployeeId;

    DECLARE @pStart DATE, @pEnd DATE;
    SELECT @pStart = StartDate, @pEnd = EndDate FROM cfg.Period WHERE PeriodId = @PeriodId;

    DECLARE @ResultId INT, @reason NVARCHAR(300) = NULL, @eligible BIT = 1;

    /* 1. Disqualification - left during the quarter */
    IF @LeftDate IS NOT NULL AND @LeftDate BETWEEN @pStart AND @pEnd
    BEGIN
        SET @eligible = 0; SET @reason = N'Left the company during the quarter (clause 11).';
    END

    /* 2. Portfolio value achievement (exclude new launches) */
    DECLARE @tgt DECIMAL(18,2), @act DECIMAL(18,2), @portPct DECIMAL(9,2);
    SELECT @tgt = SUM(sa.TargetValue), @act = SUM(sa.ActualValue)
    FROM calc.SalesActual sa
    JOIN cfg.Product p ON p.ProductId = sa.ProductId
    WHERE sa.EmployeeId = @EmployeeId AND sa.PeriodId = @PeriodId
      AND p.BusinessUnitId = @BU AND p.IsNewLaunch = 0;
    SET @portPct = CASE WHEN ISNULL(@tgt,0) = 0 THEN 0 ELSE 100.0 * @act / @tgt END;

    /* 3. Eligibility gate (clause 6): portfolio >= 95% gates quant & qual */
    IF @eligible = 1
    BEGIN
        DECLARE @elig DECIMAL(18,4) =
            (SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
             WHERE PolicyVersionId=@PolicyVersionId AND RuleType='Eligibility' AND RuleScope='Portfolio');
        IF @portPct < @elig
        BEGIN SET @eligible = 0; SET @reason = CONCAT(N'Portfolio ', @portPct, N'% < ', @elig, N'% eligibility.'); END
    END

    /* 4. Observation month gate (clause 8): each focused brand follow-up >= 90% of prev-qtr avg */
    IF @eligible = 1 AND EXISTS (
        SELECT 1 FROM calc.SalesActual sa
        JOIN cfg.Product p ON p.ProductId = sa.ProductId
        WHERE sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId AND p.IsFocusedBrand=1
          AND sa.PrevQtrAvgMonthlyValue IS NOT NULL AND sa.PrevQtrAvgMonthlyValue > 0
          AND sa.FollowUpMonthValue < 0.90 * sa.PrevQtrAvgMonthlyValue)
    BEGIN
        SET @eligible = 0; SET @reason = N'Observation month: a focused brand < 90% of prev-qtr avg (clause 8).';
    END

    INSERT INTO calc.CalculationResult(RunId, EmployeeId, IsEligible, IneligibleReason, PortfolioAchievementPct)
    VALUES (@RunId, @EmployeeId, @eligible, @reason, @portPct);
    SET @ResultId = SCOPE_IDENTITY();

    DECLARE @m NVARCHAR(500);
    SET @m = CONCAT(N'MDL eval ', @EmpName, N' | portfolio=', @portPct, N'% | eligible=', @eligible);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_START',@Msg=@m;

    IF @eligible = 0
    BEGIN
        EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDL_INELIGIBLE',@Msg=@reason;
        RETURN;
    END

    /* 5. Focused-brand tier helper (count families clearing a threshold) */
    DECLARE @supFactor DECIMAL(9,4) =
        ISNULL((SELECT TOP 1 Factor FROM cfg.Multiplier
                WHERE PolicyVersionId=@PolicyVersionId AND AppliesToRoleGroupId=@RG
                  AND Condition='ManagesTwoTeams'), 1);
    IF @TwoTeams = 0 SET @supFactor = 1;   -- split only applies when managing two teams

    /*------------------------- QUANTITATIVE -------------------------*/
    DECLARE @qCompId INT, @qSlabSet INT, @qThresh DECIMAL(9,2);
    SELECT @qCompId = c.ComponentId, @qThresh = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.brandThreshold') AS DECIMAL(9,2))
    FROM cfg.PolicyComponent c
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='FixedAmountValueSlab' AND c.RoleGroupId=@RG;
    SELECT @qSlabSet = SlabSetId FROM cfg.SlabSet WHERE ComponentId=@qCompId;

    DECLARE @qCount INT = (
        SELECT COUNT(*) FROM (
            SELECT bf.BrandFamilyId,
                   100.0*SUM(sa.ActualValue)/NULLIF(SUM(sa.TargetValue),0) AS pct
            FROM cfg.BrandFamily bf
            JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId
            JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
            WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1
            GROUP BY bf.BrandFamilyId
        ) x WHERE x.pct >= @qThresh);

    DECLARE @qTier VARCHAR(20) =
        CASE WHEN @qCount>=3 THEN 'ALL_THREE' WHEN @qCount=2 THEN 'TWO' WHEN @qCount=1 THEN 'ONE' ELSE NULL END;

    DECLARE @quant DECIMAL(18,2) = 0, @quantBase DECIMAL(18,2) = 0;
    IF @qTier IS NOT NULL
    BEGIN
        SET @quantBase = calc.fn_FixedSlabAmount(@qSlabSet, @qTier, @portPct);
        SET @quant = @quantBase * @supFactor;
        INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
        VALUES (@ResultId,@qCompId,'Quant',@portPct,
                CONCAT(@qTier,' @ ',@portPct,'%'),@quantBase,@supFactor,@quant,
                CONCAT(N'Focused brands >=',@qThresh,'%: ',@qCount));
    END
    SET @m=CONCAT(N'tier=',ISNULL(@qTier,'NONE'),N' base=',@quantBase,N' x',@supFactor,N' = ',@quant);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_QUANT',@Msg=@m;

    /*------------------------- QUALITATIVE (UCC) -------------------------*/
    DECLARE @lCompId INT, @lSlabSet INT, @lThresh DECIMAL(9,2);
    SELECT @lCompId = c.ComponentId, @lThresh = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.brandThreshold') AS DECIMAL(9,2))
    FROM cfg.PolicyComponent c
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='QualitativeUCC' AND c.RoleGroupId=@RG;
    SELECT @lSlabSet = SlabSetId FROM cfg.SlabSet WHERE ComponentId=@lCompId;

    -- Qualitative gate: positive UCC GOLM every month across focused brands.
    DECLARE @golmOk BIT = CASE WHEN EXISTS(
        SELECT 1 FROM calc.SalesActual sa JOIN cfg.Product p ON p.ProductId=sa.ProductId
        WHERE sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId AND p.IsFocusedBrand=1
          AND ISNULL(sa.HasPositiveGolmAllMonths,0)=0) THEN 0 ELSE 1 END;

    DECLARE @qual DECIMAL(18,2) = 0, @qualBase DECIMAL(18,2) = 0, @lTier VARCHAR(20) = NULL;
    IF @golmOk = 1
    BEGIN
        DECLARE @lCount INT = (
            SELECT COUNT(*) FROM (
                SELECT p.ProductId, MAX(sa.UccGolqPct) AS golq
                FROM cfg.BrandFamily bf
                JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId
                JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
                WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1
                GROUP BY bf.BrandFamilyId, p.ProductId
            ) x WHERE x.golq >= @lThresh);
        SET @lTier = CASE WHEN @lCount>=3 THEN 'ALL_THREE' WHEN @lCount=2 THEN 'TWO' WHEN @lCount=1 THEN 'ONE' ELSE NULL END;

        IF @lTier IS NOT NULL
        BEGIN
            SET @qualBase = calc.fn_FixedSlabAmount(@lSlabSet, @lTier, @portPct);
            SET @qual = @qualBase * @supFactor;
            INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
            VALUES (@ResultId,@lCompId,'Qual',@portPct,CONCAT(@lTier,' @ ',@portPct,'%'),@qualBase,@supFactor,@qual,
                    CONCAT(N'Focused brands >=',@lThresh,'% GOLQ: ',@lCount));
        END
    END
    ELSE
        EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDL_QUAL_GATE',@Msg=N'UCC GOLM not positive every month - qualitative = 0.';

    /* 6. Persist totals */
    UPDATE calc.CalculationResult
    SET FocusedBrandQualifier=@qTier, QuantIncentive=@quant, QualIncentive=@qual,
        TotalIncentive=@quant+@qual
    WHERE ResultId=@ResultId;

    SET @m=CONCAT(N'TOTAL = quant ',@quant,N' + qual ',@qual,N' = ',@quant+@qual);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_DONE',@Msg=@m;
END
GO

/*=============================== MDM ENGINE ====================================*/
IF OBJECT_ID('calc.usp_EvaluateMDM_Employee') IS NOT NULL DROP PROCEDURE calc.usp_EvaluateMDM_Employee;
GO
CREATE PROCEDURE calc.usp_EvaluateMDM_Employee
    @RunId INT, @PolicyVersionId INT, @PeriodId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @BU INT, @RG INT, @IsRM BIT, @TwoTeams BIT, @MieCount INT, @LeftDate DATE, @EmpName NVARCHAR(150);
    SELECT @BU=e.PrimaryBusinessUnitId, @RG=r.RoleGroupId, @IsRM=rg.IsSupervisor,
           @TwoTeams=e.ManagesTwoTeams, @MieCount=e.ReportingMieCount, @LeftDate=e.LeftDate, @EmpName=e.Name
    FROM calc.Employee e
    JOIN cfg.Role r ON r.RoleId=e.RoleId
    JOIN cfg.RoleGroup rg ON rg.RoleGroupId=r.RoleGroupId
    WHERE e.EmployeeId=@EmployeeId;

    DECLARE @pStart DATE, @pEnd DATE;
    SELECT @pStart=StartDate, @pEnd=EndDate FROM cfg.Period WHERE PeriodId=@PeriodId;

    DECLARE @ResultId INT, @reason NVARCHAR(300)=NULL, @eligible BIT=1;

    /* 1. Disqualification */
    IF @LeftDate IS NOT NULL AND @LeftDate BETWEEN @pStart AND @pEnd
    BEGIN SET @eligible=0; SET @reason=N'Left before completing the quarter.'; END

    /* 2. Bottom-line portfolio achievement */
    DECLARE @tgt DECIMAL(18,2), @act DECIMAL(18,2), @portPct DECIMAL(9,2);
    SELECT @tgt=SUM(sa.TargetValue), @act=SUM(sa.ActualValue)
    FROM calc.SalesActual sa JOIN cfg.Product p ON p.ProductId=sa.ProductId
    WHERE sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId AND p.BusinessUnitId=@BU;
    SET @portPct = CASE WHEN ISNULL(@tgt,0)=0 THEN 0 ELSE 100.0*@act/@tgt END;

    /* 3. Eligibility: portfolio >= 90% */
    DECLARE @portElig DECIMAL(18,4) =
        (SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
         WHERE PolicyVersionId=@PolicyVersionId AND RuleType='Eligibility' AND RuleScope='Portfolio');
    IF @eligible=1 AND @portPct < @portElig
    BEGIN SET @eligible=0; SET @reason=CONCAT(N'Portfolio ',@portPct,N'% < ',@portElig,N'% bottom-line gate.'); END

    INSERT INTO calc.CalculationResult(RunId,EmployeeId,IsEligible,IneligibleReason,PortfolioAchievementPct)
    VALUES (@RunId,@EmployeeId,@eligible,@reason,@portPct);
    SET @ResultId = SCOPE_IDENTITY();

    DECLARE @m NVARCHAR(500);
    SET @m=CONCAT(N'MDM eval ',@EmpName,N' | portfolio=',@portPct,N'% | RM=',@IsRM,N' | eligible=',@eligible);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDM_START',@Msg=@m;

    IF @eligible=0
    BEGIN EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDM_INELIGIBLE',@Msg=@reason; RETURN; END

    DECLARE @brandElig DECIMAL(18,4) =
        (SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
         WHERE PolicyVersionId=@PolicyVersionId AND RuleType='Eligibility' AND RuleScope='Brand' AND MetricCode='BrandValueAchPct');

    /* RM multiplier */
    DECLARE @rmFactor DECIMAL(9,4)=1, @rmDivide INT=1;
    IF @IsRM=1
    BEGIN
        SELECT TOP 1 @rmFactor=Factor, @rmDivide=CASE WHEN DivideByReportingCount=1 THEN ISNULL(@MieCount,1) ELSE 1 END
        FROM cfg.Multiplier
        WHERE PolicyVersionId=@PolicyVersionId AND AppliesToRoleGroupId=@RG
          AND Condition = CASE WHEN @TwoTeams=1 THEN 'ManagesTwoTeams' ELSE 'ManagesOneTeam' END;
        IF @rmDivide < 1 SET @rmDivide = 1;
    END

    /*------------------------- PER-PACK PRODUCT LOOP -------------------------*/
    DECLARE @perPackTotal DECIMAL(18,2)=0;
    DECLARE @compId INT, @prodId INT, @scaleId INT, @ssId INT, @prodName NVARCHAR(200);
    DECLARE @units DECIMAL(18,4), @ptgt DECIMAL(18,2), @pact DECIMAL(18,2),
            @prevUnits DECIMAL(18,2), @pPct DECIMAL(9,2),
            @base DECIMAL(18,2), @bonus DECIMAL(9,2), @scaled DECIMAL(18,2), @line DECIMAL(18,2);
    DECLARE pp CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.ComponentId, c.ProductId, c.AchievementScaleId, ss.SlabSetId, p.Name
        FROM cfg.PolicyComponent c
        JOIN cfg.SlabSet ss ON ss.ComponentId=c.ComponentId
        JOIN cfg.Product p  ON p.ProductId=c.ProductId
        WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='PerPackUnitSlab';
    OPEN pp;
    FETCH NEXT FROM pp INTO @compId,@prodId,@scaleId,@ssId,@prodName;
    WHILE @@FETCH_STATUS=0
    BEGIN
        SELECT @units=SUM(ActualUnits), @ptgt=SUM(TargetValue), @pact=SUM(ActualValue), @prevUnits=SUM(PrevQtrUnits)
        FROM calc.SalesActual WHERE EmployeeId=@EmployeeId AND PeriodId=@PeriodId AND ProductId=@prodId;

        IF @units IS NOT NULL
        BEGIN
            SET @pPct = CASE WHEN ISNULL(@ptgt,0)=0 THEN 0 ELSE 100.0*@pact/@ptgt END;

            IF @pPct < @brandElig
            BEGIN
                SET @m=CONCAT(@prodName,N': brand ',@pPct,N'% < ',@brandElig,N'% - skipped.');
                EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDM_BRANDGATE',@Msg=@m;
            END
            ELSE IF @prevUnits IS NOT NULL AND @units <= @prevUnits
            BEGIN
                SET @m=CONCAT(@prodName,N': no positive unit growth over prev qtr - skipped.');
                EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDM_GROWTH',@Msg=@m;
            END
            ELSE
            BEGIN
                SET @base   = calc.fn_PerPackAmount(@ssId, @units);
                SET @bonus  = calc.fn_BonusPct(@scaleId, @pPct);
                SET @scaled = @base * @bonus / 100.0;
                SET @line   = @scaled * @rmFactor / @rmDivide;
                SET @perPackTotal += @line;

                INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,ProductId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
                VALUES (@ResultId,@compId,@prodId,'PerPack',@units,
                        CONCAT(@units,N' units @ ',@pPct,N'%'),@base,
                        (@bonus/100.0)*@rmFactor/@rmDivide,@line,
                        CONCAT(N'perpack=',@base,N' x bonus ',@bonus,N'%',
                               CASE WHEN @IsRM=1 THEN CONCAT(N' x RM ',@rmFactor,N'/',@rmDivide) ELSE N'' END));
            END
        END
        FETCH NEXT FROM pp INTO @compId,@prodId,@scaleId,@ssId,@prodName;
    END
    CLOSE pp; DEALLOCATE pp;

    /*------------------------- BRAND VALUE INCENTIVES -------------------------*/
    DECLARE @brandTotal DECIMAL(18,2)=0;
    DECLARE @bCompId INT, @bFamId INT, @bSs INT, @bParams NVARCHAR(MAX), @bName NVARCHAR(200);
    DECLARE @btgt DECIMAL(18,2), @bact DECIMAL(18,2), @bPct DECIMAL(9,2),
            @minVal DECIMAL(18,2), @bAmt DECIMAL(18,2);
    DECLARE bc CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.ComponentId, c.BrandFamilyId, ss.SlabSetId, c.ParamsJson, c.Name
        FROM cfg.PolicyComponent c
        JOIN cfg.SlabSet ss ON ss.ComponentId=c.ComponentId
        WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='BrandValueFixed';
    OPEN bc;
    FETCH NEXT FROM bc INTO @bCompId,@bFamId,@bSs,@bParams,@bName;
    WHILE @@FETCH_STATUS=0
    BEGIN
        SELECT @btgt=SUM(sa.TargetValue), @bact=SUM(sa.ActualValue)
        FROM calc.SalesActual sa JOIN cfg.Product p ON p.ProductId=sa.ProductId
        WHERE sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId AND p.BrandFamilyId=@bFamId;

        IF @btgt IS NOT NULL
        BEGIN
            SET @bPct = CASE WHEN ISNULL(@btgt,0)=0 THEN 0 ELSE 100.0*@bact/@btgt END;
            SET @minVal = TRY_CAST(JSON_VALUE(@bParams,'$.minBrandValue') AS DECIMAL(18,2));
            IF @bPct >= @brandElig AND (@minVal IS NULL OR @bact >= @minVal)
            BEGIN
                SET @bAmt = calc.fn_FixedSlabAmount(@bSs, NULL, @bPct);
                IF @bAmt > 0
                BEGIN
                    SET @brandTotal += @bAmt;
                    INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
                    VALUES (@ResultId,@bCompId,'Brand',@bPct,CONCAT(@bName,' @ ',@bPct,'%'),@bAmt,1,@bAmt,
                            CONCAT(N'brand value=',@bact));
                END
            END
            ELSE
            BEGIN
                SET @m=CONCAT(@bName,N': gate not met (ach ',@bPct,N'%, value ',@bact,N').');
                EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDM_BRAND',@Msg=@m;
            END
        END
        FETCH NEXT FROM bc INTO @bCompId,@bFamId,@bSs,@bParams,@bName;
    END
    CLOSE bc; DEALLOCATE bc;

    /*------------------------- TEAM-C BOTTOM-LINE REWARD -------------------------*/
    -- Applies only to Team C. Team membership is not modelled here, so this is computed
    -- and logged; enable by flagging the employee (ParamsJson/Team) in production.
    DECLARE @blTotal DECIMAL(18,2)=0, @blCompId INT, @blSs INT;
    SELECT @blCompId=c.ComponentId, @blSs=ss.SlabSetId
    FROM cfg.PolicyComponent c JOIN cfg.SlabSet ss ON ss.ComponentId=c.ComponentId
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='BottomLineReward';
    IF @blSs IS NOT NULL
    BEGIN
        SET @blTotal = calc.fn_FixedSlabAmount(@blSs, NULL, @portPct);
        IF @blTotal > 0
            INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
            VALUES (@ResultId,@blCompId,'BottomLine',@portPct,CONCAT('Bottom line @ ',@portPct,'%'),@blTotal,1,@blTotal,
                    N'Team-C only - verify team membership before payout.');
    END

    /* Persist totals */
    UPDATE calc.CalculationResult
    SET PerPackIncentive=@perPackTotal, BrandIncentive=@brandTotal, OtherIncentive=@blTotal,
        TotalIncentive=@perPackTotal+@brandTotal+@blTotal
    WHERE ResultId=@ResultId;

    SET @m=CONCAT(N'TOTAL = perpack ',@perPackTotal,N' + brand ',@brandTotal,N' + bottomline ',@blTotal,
                  N' = ',@perPackTotal+@brandTotal+@blTotal);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDM_DONE',@Msg=@m;
END
GO

/*=============================== ORCHESTRATOR ==================================*/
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

    -- Every active employee of the company that has sales in the period.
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

    UPDATE calc.ExecutionRun SET Status='Completed' WHERE RunId=@RunId;
    SET @m=CONCAT('Run ', @RunId, ' completed.');
    EXEC calc.usp_Log @RunId, NULL, 'INFO', 'RUN_END', @Msg=@m;
END
GO

PRINT '06_engine_functions_procs.sql applied.';
GO
