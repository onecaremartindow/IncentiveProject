/*====================================================================================
  14_knights_engine.sql  -  MonthlyPerPack evaluator (MDL Knights) + dispatch wiring
  ------------------------------------------------------------------------------------
  calc.usp_EvaluateMDL_Knights computes BOTH incentive paths of the Knights policy and
  sums them.  The two paths are role-exclusive in the source sheet (a TM earns only the
  per-pack path; an FM/SM/HOS earns only the value-wise path), and they stay exclusive
  here because the per-pack components are gated to the TM role group and the value-wise
  slabs are keyed by the FM/SM/HOS designation - so running both for every employee is
  safe (the irrelevant path returns 0).

  (1) PRODUCT-WISE PER-PACK  (TM)
      per product: rate = per-pack rate chosen by the product's VALUE-achievement band
                   line = ActualUnits x rate
      per brand  : sum the product lines, then apply the brand discounted-sales
                   contribution cut-off / cap (ParamsJson $.perPackCutoffDisc / $.perPackCap
                   / $.perPackCapAchPct on the Orpase & Cal One value-wise components):
                     contribution <= cut-off                         -> pay the full brand sum
                     contribution >  cut-off AND brand VALUE ach >= capAch (100%) -> flat cap (8000)
                     contribution >  cut-off AND brand ach < that    -> 0
                   The cap is gated on BRAND VALUE ACHIEVEMENT (not on the raw per-pack).

  (2) VALUE-WISE FM/SM/HOS   (per brand "slot")
      base = fixed PKR looked up by the brand VALUE-achievement band (>=94.5 / >=99.5 /
             >=105.5; below 94.5 -> 0) x the employee's designation (FM/SM/HOS).
      Orpase & Cal One only, then a discounted-sales-contribution deduction
      (ParamsJson $.vwDiscFull / $.vwDiscZero):
             contribution <= vwDiscFull                 -> pay the full base
             vwDiscFull < contribution < vwDiscZero      -> pay 5% of base
             contribution >= vwDiscZero                  -> pay 0
      The other four brands (Proxen/Dowvent/Dowvent-S/Dydrova) have no deduction.
      Each slot is bound to its own brand-aggregate pseudo-product (ProductId) so Dowvent
      and Dowvent-S - which share one brand family but have different grids - stay distinct.

  Brand value achievement + discount contribution come from the brand-aggregate rows
  (products with IsNewLaunch=1, loaded from the workbook Summary).  Everything is
  config-driven (slab rates/amounts, cut-off, cap, deduction thresholds) - no hard-coded
  numbers.  The SFE / coverage clause (Summary cols AZ-BD) is still NOT applied here.
====================================================================================*/
USE IncentiveEngine;
GO

IF OBJECT_ID('calc.usp_EvaluateMDL_Knights') IS NOT NULL DROP PROCEDURE calc.usp_EvaluateMDL_Knights;
GO
CREATE PROCEDURE calc.usp_EvaluateMDL_Knights
    @RunId INT, @PolicyVersionId INT, @PeriodId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @rgId INT = (SELECT r.RoleGroupId FROM calc.Employee e JOIN cfg.Role r ON r.RoleId=e.RoleId
                         WHERE e.EmployeeId=@EmployeeId);
    DECLARE @roleCode VARCHAR(30) = (SELECT r.Code FROM calc.Employee e JOIN cfg.Role r ON r.RoleId=e.RoleId
                                     WHERE e.EmployeeId=@EmployeeId);

    INSERT calc.CalculationResult(RunId,EmployeeId,IsEligible,PerPackIncentive,BrandIncentive,TotalIncentive)
    VALUES(@RunId,@EmployeeId,1,0,0,0);
    DECLARE @ResultId INT = SCOPE_IDENTITY();

    IF OBJECT_ID('tempdb..#bp') IS NOT NULL DROP TABLE #bp;
    IF OBJECT_ID('tempdb..#ba') IS NOT NULL DROP TABLE #ba;
    IF OBJECT_ID('tempdb..#paid') IS NOT NULL DROP TABLE #paid;
    IF OBJECT_ID('tempdb..#vw') IS NOT NULL DROP TABLE #vw;

    /*==========================================================================
      (1) PRODUCT-WISE PER-PACK  (TM role components only)
    ==========================================================================*/
    ;WITH pp AS (
        SELECT pc.ComponentId, p.BrandFamilyId, sa.ActualUnits AS units,
               valach = 100.0*sa.ActualValue/NULLIF(sa.TargetValue,0)
        FROM cfg.PolicyComponent pc
        JOIN cfg.Product p         ON p.ProductId = pc.ProductId
        JOIN calc.SalesActual sa   ON sa.ProductId=pc.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
        WHERE pc.PolicyVersionId=@PolicyVersionId AND pc.ComponentType='PerPackUnitSlab'
          AND pc.IsActive=1 AND pc.RoleGroupId=@rgId
    ),
    rated AS (
        SELECT pp.BrandFamilyId, pp.units,
               rate = (SELECT TOP 1 s.OutputValue
                       FROM cfg.SlabSet ss JOIN cfg.Slab s ON s.SlabSetId=ss.SlabSetId
                       WHERE ss.ComponentId=pp.ComponentId AND s.QualifierKey IS NULL
                         AND pp.valach >= s.LowerBound AND (pp.valach <= s.UpperBound OR s.IsTopSlab=1)
                       ORDER BY s.LowerBound DESC)
        FROM pp
    )
    SELECT BrandFamilyId, rawSum = CAST(SUM(units * ISNULL(rate,0)) AS DECIMAL(18,2))
    INTO #bp
    FROM rated
    GROUP BY BrandFamilyId;

    -- brand value achievement + discount contribution for the CAP-BEARING brands only
    -- (Orpase/Cal One).  The EXISTS filter keeps #ba to one row per brand family, so the
    -- Dowvent family (two brand-aggregate rows, no cap) can never double-count here.
    SELECT p.BrandFamilyId,
           ach  = CAST(100.0*sa.ActualValue/NULLIF(sa.TargetValue,0) AS DECIMAL(9,2)),
           disc = sa.DiscountPct
    INTO #ba
    FROM calc.SalesActual sa JOIN cfg.Product p ON p.ProductId=sa.ProductId
    WHERE sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId AND p.IsNewLaunch=1
      AND EXISTS (SELECT 1 FROM cfg.PolicyComponent vc
                  WHERE vc.PolicyVersionId=@PolicyVersionId AND vc.ComponentType='BrandValueFixed'
                    AND vc.BrandFamilyId=p.BrandFamilyId
                    AND JSON_VALUE(vc.ParamsJson,'$.perPackCutoffDisc') IS NOT NULL);

    SELECT bp.BrandFamilyId, bp.rawSum, ba.disc, ba.ach, bc.cutoff, bc.cap, bc.capAch,
           pay = CAST(CASE
                     WHEN bc.cutoff IS NULL OR ba.disc IS NULL OR ba.disc <= bc.cutoff THEN bp.rawSum
                     WHEN ba.ach >= bc.capAch THEN bc.cap
                     ELSE 0 END AS DECIMAL(18,2))
    INTO #paid
    FROM #bp bp
    LEFT JOIN #ba ba ON ba.BrandFamilyId = bp.BrandFamilyId
    LEFT JOIN (
        SELECT vc.BrandFamilyId,
               cutoff = TRY_CONVERT(DECIMAL(9,2),  JSON_VALUE(vc.ParamsJson,'$.perPackCutoffDisc')),
               cap    = TRY_CONVERT(DECIMAL(18,2), JSON_VALUE(vc.ParamsJson,'$.perPackCap')),
               capAch = TRY_CONVERT(DECIMAL(9,2),  JSON_VALUE(vc.ParamsJson,'$.perPackCapAchPct'))
        FROM cfg.PolicyComponent vc
        WHERE vc.PolicyVersionId=@PolicyVersionId AND vc.ComponentType='BrandValueFixed'
          AND JSON_VALUE(vc.ParamsJson,'$.perPackCutoffDisc') IS NOT NULL
    ) bc ON bc.BrandFamilyId = bp.BrandFamilyId;

    INSERT calc.CalculationResultDetail(ResultId,ComponentId,ProductId,LineType,MetricValue,BaseAmount,MultiplierApplied,LineAmount,Notes)
    SELECT @ResultId, NULL, NULL, 'PerPack', pd.ach, pd.rawSum, 1, pd.pay,
           CONCAT('Brand ', bf.Code, ': raw=', CONVERT(VARCHAR(20),pd.rawSum),
                  ' disc%=', ISNULL(CONVERT(VARCHAR(20),pd.disc),'-'),
                  ' ach%=', ISNULL(CONVERT(VARCHAR(20),pd.ach),'-'),
                  CASE WHEN pd.cutoff IS NOT NULL AND pd.disc > pd.cutoff
                       THEN CONCAT(' > cutoff ',CONVERT(VARCHAR(20),pd.cutoff),
                                   CASE WHEN pd.ach >= pd.capAch THEN CONCAT(' & ach>=',CONVERT(VARCHAR(20),pd.capAch),' -> cap ',CONVERT(VARCHAR(20),pd.cap))
                                        ELSE ' & ach below threshold -> 0' END)
                       ELSE '' END,
                  ' -> pay=', CONVERT(VARCHAR(20),pd.pay))
    FROM #paid pd JOIN cfg.BrandFamily bf ON bf.BrandFamilyId=pd.BrandFamilyId;

    DECLARE @perpack DECIMAL(18,2) = (SELECT ISNULL(SUM(pay),0) FROM #paid);

    /*==========================================================================
      (2) VALUE-WISE  FM/SM/HOS  (one slot per brand-aggregate pseudo-product)
          base is 0 for any designation with no matching slab (e.g. a TM), so this
          path contributes nothing to a TM's total.
    ==========================================================================*/
    ;WITH vwc AS (
        SELECT c.ComponentId, c.BrandFamilyId, c.ProductId, c.ParamsJson,
               ach  = CAST(100.0*sa.ActualValue/NULLIF(sa.TargetValue,0) AS DECIMAL(9,2)),
               disc = sa.DiscountPct
        FROM cfg.PolicyComponent c
        JOIN calc.SalesActual sa ON sa.ProductId=c.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
        WHERE c.PolicyVersionId=@PolicyVersionId AND c.ComponentType='BrandValueFixed'
          AND c.IsActive=1 AND c.ProductId IS NOT NULL
    ),
    based AS (
        SELECT v.ComponentId, v.BrandFamilyId, v.ProductId, v.ach, v.disc, v.ParamsJson,
               base = (SELECT TOP 1 s.OutputValue
                       FROM cfg.SlabSet ss JOIN cfg.Slab s ON s.SlabSetId=ss.SlabSetId
                       WHERE ss.ComponentId=v.ComponentId AND s.QualifierKey=@roleCode
                         AND v.ach >= s.LowerBound AND (v.ach <= s.UpperBound OR s.IsTopSlab=1)
                       ORDER BY s.LowerBound DESC)
        FROM vwc v
    )
    SELECT b.ComponentId, b.BrandFamilyId, b.ProductId, b.ach, b.disc,
           base   = CAST(ISNULL(b.base,0) AS DECIMAL(18,2)),
           vwFull = TRY_CONVERT(DECIMAL(9,2), JSON_VALUE(b.ParamsJson,'$.vwDiscFull')),
           vwZero = TRY_CONVERT(DECIMAL(9,2), JSON_VALUE(b.ParamsJson,'$.vwDiscZero')),
           pay = CAST(CASE
                   WHEN ISNULL(b.base,0)=0 THEN 0
                   WHEN TRY_CONVERT(DECIMAL(9,2), JSON_VALUE(b.ParamsJson,'$.vwDiscFull')) IS NULL
                        OR b.disc IS NULL
                        OR b.disc <= TRY_CONVERT(DECIMAL(9,2), JSON_VALUE(b.ParamsJson,'$.vwDiscFull'))
                        THEN b.base
                   WHEN b.disc < TRY_CONVERT(DECIMAL(9,2), JSON_VALUE(b.ParamsJson,'$.vwDiscZero'))
                        THEN b.base * 0.05
                   ELSE 0 END AS DECIMAL(18,2))
    INTO #vw
    FROM based b;

    INSERT calc.CalculationResultDetail(ResultId,ComponentId,ProductId,LineType,MetricValue,BaseAmount,MultiplierApplied,LineAmount,Notes)
    SELECT @ResultId, vw.ComponentId, vw.ProductId, 'ValueWise', vw.ach, vw.base, 1, vw.pay,
           CONCAT('Slot ', pr.Code, ' value-wise [', @roleCode, ']: ach%=', CONVERT(VARCHAR(20),vw.ach),
                  ' base=', CONVERT(VARCHAR(20),vw.base),
                  CASE WHEN vw.vwFull IS NOT NULL AND vw.disc IS NOT NULL AND vw.disc > vw.vwFull
                       THEN CONCAT(' disc%=',CONVERT(VARCHAR(20),vw.disc),
                                   CASE WHEN vw.disc < vw.vwZero THEN ' -> x0.05' ELSE ' -> x0' END)
                       ELSE '' END,
                  ' -> pay=', CONVERT(VARCHAR(20),vw.pay))
    FROM #vw vw JOIN cfg.Product pr ON pr.ProductId=vw.ProductId
    WHERE vw.base > 0;

    DECLARE @valuewise DECIMAL(18,2) = (SELECT ISNULL(SUM(pay),0) FROM #vw);

    UPDATE calc.CalculationResult
       SET PerPackIncentive=@perpack, BrandIncentive=@valuewise, TotalIncentive=@perpack+@valuewise
     WHERE ResultId=@ResultId;

    DROP TABLE #bp; DROP TABLE #ba; DROP TABLE #paid; DROP TABLE #vw;
END
GO

/*---- dispatch: add the MonthlyPerPack branch to the orchestrator ----*/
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

PRINT '14_knights_engine.sql applied.';
GO
