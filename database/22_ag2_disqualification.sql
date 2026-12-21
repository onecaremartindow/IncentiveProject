/*====================================================================================
  22_ag2_disqualification.sql  -  Apply the configured disqualification rule in AG2
  ------------------------------------------------------------------------------------
  The AG2Monthly evaluator (usp_EvaluateMDL_AG2) previously marked every employee
  eligible.  This adds the configured RuleType='Disqualification' with
  MetricCode='LeftDuringMonth': if the employee's LeftDate falls within the selected
  period, the employee is disqualified (all incentive = 0) with a recorded reason.
  Everything else (product-wise per-pack calc, Musidin team-unit ladder) is unchanged.
  Generic: the rule is read from cfg.RuleDef, so it applies to every AG2Monthly policy
  that configures it.  Idempotent re-create.
====================================================================================*/
USE IncentiveEngine;
GO

IF OBJECT_ID('calc.usp_EvaluateMDL_AG2') IS NOT NULL DROP PROCEDURE calc.usp_EvaluateMDL_AG2;
GO
CREATE PROCEDURE calc.usp_EvaluateMDL_AG2
    @RunId INT, @PolicyVersionId INT, @PeriodId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @rgCode VARCHAR(30), @roleCode VARCHAR(30), @empName NVARCHAR(150), @leftDate DATE;
    SELECT @rgCode = rg.Code, @roleCode = r.Code, @empName = e.Name, @leftDate = e.LeftDate
    FROM calc.Employee e
    JOIN cfg.Role r       ON r.RoleId = e.RoleId
    JOIN cfg.RoleGroup rg ON rg.RoleGroupId = r.RoleGroupId
    WHERE e.EmployeeId = @EmployeeId;

    /*---- Disqualification (left/joined/manual) is now applied CENTRALLY after the gross
           calc - see script 25: calc.fn_Disqualified + the gross/net post-pass in
           calc.usp_RunPolicy. This evaluator always computes the FULL GROSS incentive. ----*/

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
    DECLARE @compId INT, @prodId INT, @ssId INT, @prodName NVARCHAR(200), @cParams NVARCHAR(MAX);
    DECLARE @units DECIMAL(18,4), @tgt DECIMAL(18,2), @act DECIMAL(18,2),
            @ach DECIMAL(12,4), @achR INT, @rate DECIMAL(18,4), @line DECIMAL(18,4);
    DECLARE @grpKey NVARCHAR(128) = NULL, @grpSum DECIMAL(18,4) = 0, @thisGrp NVARCHAR(128);
    DECLARE @metric VARCHAR(40), @tgtU DECIMAL(18,4), @gateGrp NVARCHAR(128);

    -- Gate groups: ParamsJson {"gateGrp":"G2","gateMin":89.5} -> a group's per-pack lines pay only
    -- when the group's overall VALUE achievement >= gateMin. Pre-compute the failed groups.
    IF OBJECT_ID('tempdb..#failgrp') IS NOT NULL DROP TABLE #failgrp;
    -- The gate's achievement comes from products tagged {"gateSrc":"G"} when the group has any
    -- (e.g. a whole-portfolio pseudo-product); otherwise from the gateGrp members themselves.
    ;WITH gp AS (
        SELECT JSON_VALUE(c.ParamsJson,'$.gateGrp') AS grp, 'grp' AS role,
               TRY_CONVERT(DECIMAL(9,4), JSON_VALUE(c.ParamsJson,'$.gateMin')) AS gmin,
               ISNULL(JSON_VALUE(c.ParamsJson,'$.gateMetric'),'Value') AS gm,
               sa.ActualValue AS av, sa.TargetValue AS tv, sa.ActualUnits AS au, sa.TargetUnits AS tu
        FROM cfg.PolicyComponent c
        JOIN calc.SalesActual sa ON sa.ProductId=c.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
        WHERE c.PolicyVersionId=@PolicyVersionId AND c.IsActive=1 AND JSON_VALUE(c.ParamsJson,'$.gateGrp') IS NOT NULL
        UNION ALL
        SELECT JSON_VALUE(c.ParamsJson,'$.gateSrc') AS grp, 'src' AS role, NULL, NULL,
               sa.ActualValue, sa.TargetValue, sa.ActualUnits, sa.TargetUnits
        FROM cfg.PolicyComponent c
        JOIN calc.SalesActual sa ON sa.ProductId=c.ProductId AND sa.EmployeeId=@EmployeeId AND sa.PeriodId=@PeriodId
        WHERE c.PolicyVersionId=@PolicyVersionId AND c.IsActive=1 AND JSON_VALUE(c.ParamsJson,'$.gateSrc') IS NOT NULL
    ),
    agg AS (
        SELECT grp, MAX(gmin) AS gmin, MAX(gm) AS gm,
               SUM(CASE WHEN role='src' THEN av ELSE 0 END) AS sav, SUM(CASE WHEN role='src' THEN tv ELSE 0 END) AS stv,
               SUM(CASE WHEN role='src' THEN au ELSE 0 END) AS sau, SUM(CASE WHEN role='src' THEN tu ELSE 0 END) AS stu,
               SUM(CASE WHEN role='grp' THEN av ELSE 0 END) AS gav, SUM(CASE WHEN role='grp' THEN tv ELSE 0 END) AS gtv,
               SUM(CASE WHEN role='grp' THEN au ELSE 0 END) AS gau, SUM(CASE WHEN role='grp' THEN tu ELSE 0 END) AS gtu,
               MAX(CASE WHEN role='src' THEN 1 ELSE 0 END) AS hassrc
        FROM gp GROUP BY grp
    )
    SELECT grp INTO #failgrp FROM agg
    WHERE gmin IS NOT NULL
      AND (CASE WHEN hassrc=1
                THEN (CASE WHEN gm='Units' THEN (CASE WHEN stu>0 THEN 100.0*sau/stu ELSE 0 END) ELSE (CASE WHEN stv>0 THEN 100.0*sav/stv ELSE 0 END) END)
                ELSE (CASE WHEN gm='Units' THEN (CASE WHEN gtu>0 THEN 100.0*gau/gtu ELSE 0 END) ELSE (CASE WHEN gtv>0 THEN 100.0*gav/gtv ELSE 0 END) END)
           END) < gmin;

    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.ComponentId, c.ProductId, ss.SlabSetId, p.Name, c.ParamsJson, ss.MetricType
        FROM cfg.PolicyComponent c
        JOIN cfg.SlabSet ss ON ss.ComponentId = c.ComponentId
        JOIN cfg.Product  p ON p.ProductId    = c.ProductId
        WHERE c.PolicyVersionId = @PolicyVersionId
          AND c.ComponentType = 'AchievementBandPerPack' AND c.IsActive = 1
        ORDER BY c.SequenceNo, c.ComponentId;
    OPEN cur;
    FETCH NEXT FROM cur INTO @compId, @prodId, @ssId, @prodName, @cParams, @metric;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT @units = SUM(ActualUnits), @tgtU = SUM(TargetUnits), @tgt = SUM(TargetValue), @act = SUM(ActualValue)
        FROM calc.SalesActual
        WHERE EmployeeId = @EmployeeId AND PeriodId = @PeriodId AND ProductId = @prodId;

        IF ISNULL(@units,0) <> 0 OR ISNULL(@act,0) <> 0 OR ISNULL(@tgt,0) <> 0
        BEGIN
            -- Achievement basis: unit-ach when the slab set is MetricType='Units', else value-ach.
            SET @ach = CASE WHEN @metric = 'Units'
                            THEN CASE WHEN ISNULL(@tgtU,0)=0 THEN 0 ELSE 100.0 * @units / @tgtU END
                            ELSE CASE WHEN ISNULL(@tgt,0)=0 THEN 0 ELSE 100.0 * @act / @tgt END END;
            -- Band on the whole-percent: CEIL when ParamsJson {"achRound":"ceil"}, else nearest.
            SET @achR = CASE WHEN JSON_VALUE(@cParams,'$.achRound') = 'ceil'
                             THEN CONVERT(INT, CEILING(@ach)) ELSE CONVERT(INT, ROUND(@ach, 0)) END;
            SET @rate = (
                SELECT TOP 1 s.OutputValue
                FROM cfg.Slab s
                WHERE s.SlabSetId = @ssId AND s.QualifierKey IN (@roleCode, @rgCode)
                  AND s.LowerBound <= @achR AND (@achR <= s.UpperBound OR s.IsTopSlab = 1)
                ORDER BY s.LowerBound DESC);
            -- Each product line is exact (rate x units). Rounding happens at the GROUP subtotal:
            -- ParamsJson {"grp":"<family>"} groups products; default group = the component itself,
            -- i.e. per-product rounding (reproduces the AG sheet). BH1 groups by brand family to
            -- match its per-family "Total Incentive Payable" subtotals.
            -- Group gate: if this product's gate-group did not clear its threshold, it pays nothing.
            -- gateGrp may list several groups separated by commas; ALL must clear (AND), so the
            -- rate is zeroed if ANY listed group is in #failgrp. A single group name (no comma)
            -- behaves exactly as before.
            SET @gateGrp = JSON_VALUE(@cParams, '$.gateGrp');
            IF @gateGrp IS NOT NULL AND EXISTS (
                   SELECT 1 FROM STRING_SPLIT(@gateGrp, ',') ss
                   JOIN #failgrp f ON f.grp = LTRIM(RTRIM(ss.value)))
                SET @rate = 0;
            SET @line = ISNULL(@rate,0) * ISNULL(@units,0);
            SET @thisGrp = ISNULL(JSON_VALUE(@cParams, '$.grp'), CONVERT(NVARCHAR(20), @compId));
            IF @grpKey IS NOT NULL AND @thisGrp <> @grpKey
            BEGIN SET @total += ROUND(@grpSum, 0); SET @grpSum = 0; END
            SET @grpKey = @thisGrp;
            SET @grpSum += @line;

            INSERT calc.CalculationResultDetail(ResultId, ComponentId, ProductId, LineType, MetricValue,
                    SlabLabel, BaseAmount, MultiplierApplied, LineAmount, Notes)
            VALUES (@ResultId, @compId, @prodId, 'PerPack', @achR,
                    CONCAT(@prodName, N' [', @rgCode, N'] @ ', @achR, N'%'),
                    @units, ISNULL(@rate,0), @line,
                    CONCAT(N'units ', @units, N' x ', ISNULL(@rate,0), N'/pack (value ach ', @ach, N'% rounded ', @achR, N'%)'));
        END
        FETCH NEXT FROM cur INTO @compId, @prodId, @ssId, @prodName, @cParams, @metric;
    END
    CLOSE cur; DEALLOCATE cur;
    IF @grpKey IS NOT NULL SET @total += ROUND(@grpSum, 0);   -- flush the final group subtotal

    /*---- Musidin Brand team unit-ladder earning (sheet J/K/L "TM Earning" block) ----*/
    DECLARE @teamLine DECIMAL(18,2) = 0;
    DECLARE @tlComp INT, @tlSs INT;
    SELECT @tlComp = c.ComponentId, @tlSs = ss.SlabSetId
    FROM cfg.PolicyComponent c
    JOIN cfg.SlabSet ss ON ss.ComponentId = c.ComponentId
    WHERE c.PolicyVersionId = @PolicyVersionId AND c.ComponentType = 'TeamUnitLadderEarning' AND c.IsActive = 1;

    IF @tlComp IS NOT NULL
    BEGIN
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
        ELSE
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

    -- @total is already the sum of rounded group subtotals (per-product by default = AG per-line rounding).
    UPDATE calc.CalculationResult
        SET PerPackIncentive = @total, TotalIncentive = @total + @teamLine
        WHERE ResultId = @ResultId;

    DECLARE @m NVARCHAR(500) =
        CONCAT(N'AG2 ', @empName, N' [', @rgCode, N'] overall value ach=', @ovPct, N'% | products=', @total, N' | Musidin=', @teamLine);
    EXEC calc.usp_Log @RunId, @ResultId, 'INFO', 'AG2_DONE', @Msg = @m;
END
GO

PRINT '22_ag2_disqualification.sql applied.';
GO
