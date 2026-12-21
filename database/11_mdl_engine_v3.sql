/*====================================================================================
  11_mdl_engine_v3.sql  -  MDL engine with DYNAMIC UCC (qualitative) calculation
  ------------------------------------------------------------------------------------
  Same as 08_mdl_engine_v2 (config-driven thresholds, per-brand Observation Month,
  rounding bands) EXCEPT the qualitative tier is now derived from the raw Unique
  Chemist Count data in calc.UccMonthly / calc.UccPriorQuarter instead of the
  pre-computed flags on calc.SalesActual:

     GOLM gate  : for every in-quarter month, UCC(month) > UCC(previous month)
     GOLQ %     : 100 * (SUM in-quarter UCC - PrevQtrUccTotal) / PrevQtrUccTotal
     qual brand counts iff  GOLM positive every month
                            AND GOLQ% >= brandThreshold
                            AND (requireObservation=0 OR observation-month% >= obThreshold)

  Backward compatible: if no UccMonthly rows exist for the employee/period (e.g. the
  PV1 demo), the engine falls back to the legacy calc.SalesActual flags
  (HasPositiveGolmAllMonths, UccGolqPct), so 07_demo_examples still reproduces exactly.
  Quantitative logic is unchanged from v2.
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

    /* 1. Disqualification (left/joined/manual/maintenance) is now applied CENTRALLY after the
          gross calc - see script 25: calc.fn_Disqualified + the gross/net post-pass in
          calc.usp_RunPolicy. This evaluator always computes the FULL GROSS incentive; the
          portfolio eligibility gate below is a QUALIFICATION criterion and stays here. */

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

    /*------------------------- QUANTITATIVE (unchanged) -------------------------*/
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
            JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId AND p.IsNewLaunch = 0 AND p.IsActive = 1
            JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
            WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1 AND bf.IsActive=1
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

    /*------------------------- QUALITATIVE (UCC - DYNAMIC) -------------------------*/
    DECLARE @lCompId INT, @lSlabSet INT, @lThresh DECIMAL(9,4), @lReqOb BIT, @lOb DECIMAL(9,4);
    SELECT @lCompId = c.ComponentId,
           @lThresh = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.brandThreshold') AS DECIMAL(9,4)),
           @lReqOb  = ISNULL(TRY_CAST(JSON_VALUE(c.ParamsJson,'$.requireObservation') AS INT),0),
           @lOb     = TRY_CAST(JSON_VALUE(c.ParamsJson,'$.obThreshold') AS DECIMAL(9,4))
    FROM cfg.PolicyComponent c
    WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='QualitativeUCC' AND c.RoleGroupId=@RG;
    SELECT @lSlabSet = SlabSetId FROM cfg.SlabSet WHERE ComponentId=@lCompId;

    /* Observation-month % per focus family (value-based, shared by both paths) */
    DECLARE @lCount INT = 0;
    DECLARE @hasUcc BIT = CASE WHEN EXISTS
        (SELECT 1 FROM calc.UccMonthly WHERE PeriodId=@PeriodId AND EmployeeId=@EmployeeId) THEN 1 ELSE 0 END;

    IF @hasUcc = 1
    BEGIN
        /* Dynamic UCC: derive GOLM (all months positive) and GOLQ% from raw counts */
        ;WITH mo AS (
            SELECT um.BrandFamilyId, um.MonthStart, um.InQuarter, um.UccCount,
                   LAG(um.UccCount) OVER (PARTITION BY um.BrandFamilyId ORDER BY um.MonthStart) AS prevUcc
            FROM calc.UccMonthly um
            JOIN cfg.BrandFamily bf ON bf.BrandFamilyId=um.BrandFamilyId
            WHERE um.PeriodId=@PeriodId AND um.EmployeeId=@EmployeeId
              AND bf.BusinessUnitId=@BU AND bf.IsFocused=1 AND bf.IsActive=1
        ),
        g AS (   -- per-brand GOLM gate + in-quarter total
            SELECT BrandFamilyId,
                   SUM(CASE WHEN InQuarter=1 THEN 1 ELSE 0 END) AS inqN,
                   MIN(CASE WHEN InQuarter=1
                            THEN CASE WHEN prevUcc IS NOT NULL AND UccCount > prevUcc THEN 1 ELSE 0 END
                            ELSE 1 END) AS golmAllPos,
                   SUM(CASE WHEN InQuarter=1 THEN UccCount ELSE 0 END) AS q1Ucc
            FROM mo GROUP BY BrandFamilyId
        ),
        obs AS ( -- observation-month % per family (value-based)
            SELECT bf.BrandFamilyId,
                   CASE WHEN SUM(sa.PrevQtrAvgMonthlyValue) > 0
                        THEN 100.0*SUM(sa.FollowUpMonthValue)/SUM(sa.PrevQtrAvgMonthlyValue) END AS obpct
            FROM cfg.BrandFamily bf
            JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId AND p.IsNewLaunch = 0 AND p.IsActive = 1
            JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
            WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1 AND bf.IsActive=1
            GROUP BY bf.BrandFamilyId
        ),
        brand AS (
            SELECT g.BrandFamilyId, g.inqN, g.golmAllPos,
                   CASE WHEN up.PrevQtrUccTotal > 0
                        THEN 100.0*(g.q1Ucc - up.PrevQtrUccTotal)/up.PrevQtrUccTotal END AS golqPct,
                   o.obpct
            FROM g
            LEFT JOIN calc.UccPriorQuarter up
                   ON up.PeriodId=@PeriodId AND up.EmployeeId=@EmployeeId AND up.BrandFamilyId=g.BrandFamilyId
            LEFT JOIN obs o ON o.BrandFamilyId=g.BrandFamilyId
        )
        SELECT @lCount = COUNT(*)
        FROM brand
        WHERE golmAllPos = 1 AND inqN >= 3
          AND golqPct IS NOT NULL AND golqPct >= @lThresh
          AND (@lReqOb = 0 OR (obpct IS NOT NULL AND obpct >= @lOb));
    END
    ELSE
    BEGIN
        /* Legacy fallback: pre-computed flags on calc.SalesActual (PV1 demo) */
        SET @lCount = (
            SELECT COUNT(*) FROM (
                SELECT bf.BrandFamilyId,
                       MIN(CASE WHEN ISNULL(sa.HasPositiveGolmAllMonths,0)=1 THEN 1 ELSE 0 END) AS golm,
                       MAX(sa.UccGolqPct) AS golq,
                       CASE WHEN SUM(sa.PrevQtrAvgMonthlyValue) > 0
                            THEN 100.0*SUM(sa.FollowUpMonthValue)/SUM(sa.PrevQtrAvgMonthlyValue) END AS obpct
                FROM cfg.BrandFamily bf
                JOIN cfg.Product p ON p.BrandFamilyId=bf.BrandFamilyId AND p.IsNewLaunch = 0 AND p.IsActive = 1
                JOIN calc.SalesActual sa ON sa.ProductId=p.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
                WHERE bf.BusinessUnitId=@BU AND bf.IsFocused=1 AND bf.IsActive=1
                GROUP BY bf.BrandFamilyId
            ) x
            WHERE x.golm = 1 AND x.golq >= @lThresh
              AND (@lReqOb = 0 OR (x.obpct IS NOT NULL AND x.obpct >= @lOb)));
    END

    DECLARE @lTier VARCHAR(20) =
        CASE WHEN @lCount>=3 THEN 'ALL_THREE' WHEN @lCount=2 THEN 'TWO' WHEN @lCount=1 THEN 'ONE' ELSE NULL END;

    DECLARE @qual DECIMAL(18,2) = 0, @qualBase DECIMAL(18,2) = 0;
    IF @lTier IS NOT NULL
    BEGIN
        SET @qualBase = calc.fn_FixedSlabAmount(@lSlabSet, @lTier, @portPct);
        SET @qual = @qualBase * @supFactor;
        INSERT INTO calc.CalculationResultDetail(ResultId,ComponentId,LineType,MetricValue,SlabLabel,BaseAmount,MultiplierApplied,LineAmount,Notes)
        VALUES (@ResultId,@lCompId,'Qual',@portPct,CONCAT(@lTier,' @ ',@portPct,'%'),@qualBase,@supFactor,@qual,
                CONCAT(N'Focus brands qualified (',CASE WHEN @hasUcc=1 THEN N'dynamic UCC: GOLM+ & GOLQ>=' ELSE N'GOLM+ & GOLQ>=' END,@lThresh,'%',
                       CASE WHEN @lReqOb=1 THEN CONCAT(N' & OB>=',@lOb,'%') ELSE N'' END,N'): ',@lCount));
    END
    SET @m = CONCAT(N'qual tier=',ISNULL(@lTier,'NONE'),N' base=',@qualBase,N' x',@supFactor,N' = ',@qual,
                    N' | source=',CASE WHEN @hasUcc=1 THEN N'UCC-dynamic' ELSE N'legacy-flags' END);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_QUAL',@Msg=@m;

    /* persist */
    UPDATE calc.CalculationResult
    SET FocusedBrandQualifier=@qTier, QuantIncentive=@quant, QualIncentive=@qual, TotalIncentive=@quant+@qual
    WHERE ResultId=@ResultId;

    SET @m = CONCAT(N'TOTAL = quant ',@quant,N' + qual ',@qual,N' = ',@quant+@qual);
    EXEC calc.usp_Log @RunId,@ResultId,'INFO','MDL_DONE',@Msg=@m;
END
GO
PRINT '11_mdl_engine_v3.sql applied (MDL engine with dynamic UCC qualitative calculation).';
GO
