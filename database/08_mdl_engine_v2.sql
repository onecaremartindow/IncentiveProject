/*====================================================================================
  08_mdl_engine_v2.sql  -  Config-driven MDL engine (Observation Month per focus brand)
  ------------------------------------------------------------------------------------
  Replaces calc.usp_EvaluateMDL_Employee with a version whose thresholds and the
  Observation-Month rule are read from configuration (cfg.PolicyComponent.ParamsJson
  and cfg.RuleDef), so BH-1 Q1'26 reproduces the source workbook exactly and nothing
  is hard-coded. Backward compatible: components without the new params behave as before.

  Per-component ParamsJson keys (all optional):
     brandThreshold      - % a focus brand's metric must reach to count toward the tier
                           (quant: value ach, e.g. 94.5 ; qual: UCC GOLQ, e.g. 14.5)
     requireObservation  - 1 => the brand must ALSO pass the Observation Month gate
     obThreshold         - % the observation (follow-up) month must reach (e.g. 89.5)

  Tier logic (both tracks):
     quant brand counts  iff value-ach% >= brandThreshold
                            AND (requireObservation=0 OR ob-month% >= obThreshold)
     qual  brand counts  iff positive GOLM every month AND GOLQ% >= brandThreshold
                            AND (requireObservation=0 OR ob-month% >= obThreshold)
  Observation Month % = 100 * SUM(FollowUpMonthValue) / SUM(PrevQtrAvgMonthlyValue)
  over the focus family's products. Band + eligibility come from the slab bounds and
  the Eligibility RuleDef threshold (both configurable per policy version).
====================================================================================*/
USE IncentiveEngine;
GO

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

    DECLARE @ResultId INT, @reason NVARCHAR(300) = NULL, @eligible BIT = 1, @m NVARCHAR(500);

    /* 1. Disqualification - left during the quarter */
    IF @LeftDate IS NOT NULL AND @LeftDate BETWEEN @pStart AND @pEnd
    BEGIN SET @eligible = 0; SET @reason = N'Left the company during the quarter (clause 11).'; END

    /* 2. Total Portfolio = ALL eligible products (focus + others), excluding new launches */
    DECLARE @tgt DECIMAL(18,2), @act DECIMAL(18,2), @portPct DECIMAL(9,4);
    SELECT @tgt = SUM(sa.TargetValue), @act = SUM(sa.ActualValue)
    FROM calc.SalesActual sa
    JOIN cfg.Product p ON p.ProductId = sa.ProductId
    WHERE sa.EmployeeId = @EmployeeId AND sa.PeriodId = @PeriodId
      AND p.BusinessUnitId = @BU AND p.IsNewLaunch = 0;
    SET @portPct = CASE WHEN ISNULL(@tgt,0) = 0 THEN 0 ELSE 100.0 * @act / @tgt END;

    /* 3. Eligibility gate (configurable threshold) */
    IF @eligible = 1
    BEGIN
        DECLARE @elig DECIMAL(18,4) =
            (SELECT TOP 1 ThresholdNumeric FROM cfg.RuleDef
             WHERE PolicyVersionId=@PolicyVersionId AND RuleType='Eligibility' AND RuleScope='Portfolio');
        IF @elig IS NOT NULL AND @portPct < @elig
        BEGIN SET @eligible = 0; SET @reason = CONCAT(N'Portfolio ', @portPct, N'% < ', @elig, N'% eligibility.'); END
    END

    INSERT INTO calc.CalculationResult(RunId, EmployeeId, IsEligible, IneligibleReason, PortfolioAchievementPct)
    VALUES (@RunId, @EmployeeId, @eligible, @reason, @portPct);
    SET @ResultId = SCOPE_IDENTITY();

    SET @m = CONCAT(N'MDL eval ', @EmpName, N' | portfolio=', @portPct, N'% | eligible=', @eligible);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_START',@Msg=@m;

    IF @eligible = 0
    BEGIN EXEC calc.usp_Log @RunId,@ResultId,'WARN','MDL_INELIGIBLE',@Msg=@reason; RETURN; END

    /* supervisor split (clause 5) - only when managing two teams */
    DECLARE @supFactor DECIMAL(9,4) =
        ISNULL((SELECT TOP 1 Factor FROM cfg.Multiplier
                WHERE PolicyVersionId=@PolicyVersionId AND AppliesToRoleGroupId=@RG
                  AND Condition='ManagesTwoTeams'), 1);
    IF @TwoTeams = 0 SET @supFactor = 1;

    /*------------------------- QUANTITATIVE -------------------------*/
    DECLARE @qCompId INT, @qSlabSet INT, @qThresh DECIMAL(9,4), @qReqOb BIT, @qOb DECIMAL(9,4);
    SELECT @qCompId = c.ComponentId,
           @qThresh = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.brandThreshold') AS DECIMAL(9,4)),
           @qReqOb  = ISNULL(TRY_CAST(JSON_VALUE(c.ParamsJson,'$.requireObservation') AS INT),0),
           @qOb     = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.obThreshold') AS DECIMAL(9,4))
    FROM cfg.PolicyComponent c
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='FixedAmountValueSlab' AND c.RoleGroupId=@RG;
    SELECT @qSlabSet = SlabSetId FROM cfg.SlabSet WHERE ComponentId=@qCompId;

    DECLARE @qCount INT = (
        SELECT COUNT(*) FROM (
            SELECT bf.BrandFamilyId,
                   100.0*SUM(sa.ActualValue)/NULLIF(SUM(sa.TargetValue),0) AS vpct,
                   CASE WHEN SUM(sa.PrevQtrAvgMonthlyValue) > 0
                        THEN 100.0*SUM(sa.FollowUpMonthValue)/SUM(sa.PrevQtrAvgMonthlyValue) END AS obpct
            FROM cfg.BrandFamily bf
            JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId
            JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
            WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1
            GROUP BY bf.BrandFamilyId
        ) x
        WHERE x.vpct >= @qThresh
          AND (@qReqOb = 0 OR (x.obpct IS NOT NULL AND x.obpct >= @qOb)));

    DECLARE @qTier VARCHAR(20) =
        CASE WHEN @qCount>=3 THEN 'ALL_THREE' WHEN @qCount=2 THEN 'TWO' WHEN @qCount=1 THEN 'ONE' ELSE NULL END;

    DECLARE @quant DECIMAL(18,2) = 0, @quantBase DECIMAL(18,2) = 0;
    IF @qTier IS NOT NULL
    BEGIN
        SET @quantBase = calc.fn_FixedSlabAmount(@qSlabSet, @qTier, @portPct);
        SET @quant = @quantBase * @supFactor;
        INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
        VALUES (@ResultId,@qCompId,'Quant',@portPct,CONCAT(@qTier,' @ ',@portPct,'%'),@quantBase,@supFactor,@quant,
                CONCAT(N'Focus brands qualified (val>=',@qThresh,'%',
                       CASE WHEN @qReqOb=1 THEN CONCAT(N' & OB>=',@qOb,'%') ELSE N'' END,N'): ',@qCount));
    END
    SET @m = CONCAT(N'quant tier=',ISNULL(@qTier,'NONE'),N' base=',@quantBase,N' x',@supFactor,N' = ',@quant);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_QUANT',@Msg=@m;

    /*------------------------- QUALITATIVE (UCC) -------------------------*/
    DECLARE @lCompId INT, @lSlabSet INT, @lThresh DECIMAL(9,4), @lReqOb BIT, @lOb DECIMAL(9,4);
    SELECT @lCompId = c.ComponentId,
           @lThresh = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.brandThreshold') AS DECIMAL(9,4)),
           @lReqOb  = ISNULL(TRY_CAST(JSON_VALUE(c.ParamsJson,'$.requireObservation') AS INT),0),
           @lOb     = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.obThreshold') AS DECIMAL(9,4))
    FROM cfg.PolicyComponent c
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='QualitativeUCC' AND c.RoleGroupId=@RG;
    SELECT @lSlabSet = SlabSetId FROM cfg.SlabSet WHERE ComponentId=@lCompId;

    DECLARE @lCount INT = (
        SELECT COUNT(*) FROM (
            SELECT bf.BrandFamilyId,
                   MIN(CASE WHEN ISNULL(sa.HasPositiveGolmAllMonths,0)=1 THEN 1 ELSE 0 END) AS golm,
                   MAX(sa.UccGolqPct) AS golq,
                   CASE WHEN SUM(sa.PrevQtrAvgMonthlyValue) > 0
                        THEN 100.0*SUM(sa.FollowUpMonthValue)/SUM(sa.PrevQtrAvgMonthlyValue) END AS obpct
            FROM cfg.BrandFamily bf
            JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId
            JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
            WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1
            GROUP BY bf.BrandFamilyId
        ) x
        WHERE x.golm = 1 AND x.golq >= @lThresh
          AND (@lReqOb = 0 OR (x.obpct IS NOT NULL AND x.obpct >= @lOb)));

    DECLARE @lTier VARCHAR(20) =
        CASE WHEN @lCount>=3 THEN 'ALL_THREE' WHEN @lCount=2 THEN 'TWO' WHEN @lCount=1 THEN 'ONE' ELSE NULL END;

    DECLARE @qual DECIMAL(18,2) = 0, @qualBase DECIMAL(18,2) = 0;
    IF @lTier IS NOT NULL
    BEGIN
        SET @qualBase = calc.fn_FixedSlabAmount(@lSlabSet, @lTier, @portPct);
        SET @qual = @qualBase * @supFactor;
        INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
        VALUES (@ResultId,@lCompId,'Qual',@portPct,CONCAT(@lTier,' @ ',@portPct,'%'),@qualBase,@supFactor,@qual,
                CONCAT(N'Focus brands qualified (GOLM+ & GOLQ>=',@lThresh,'%',
                       CASE WHEN @lReqOb=1 THEN CONCAT(N' & OB>=',@lOb,'%') ELSE N'' END,N'): ',@lCount));
    END
    SET @m = CONCAT(N'qual tier=',ISNULL(@lTier,'NONE'),N' base=',@qualBase,N' x',@supFactor,N' = ',@qual);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_QUAL',@Msg=@m;

    /* persist */
    UPDATE calc.CalculationResult
    SET FocusedBrandQualifier=@qTier, QuantIncentive=@quant, QualIncentive=@qual, TotalIncentive=@quant+@qual
    WHERE ResultId=@ResultId;

    SET @m = CONCAT(N'TOTAL = quant ',@quant,N' + qual ',@qual,N' = ',@quant+@qual);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_DONE',@Msg=@m;
END
GO
PRINT '08_mdl_engine_v2.sql applied (config-driven MDL engine with per-brand Observation Month).';
GO
