/* ============================================================================
   34_mdl_salesactual_transform.sql
   Reusable, fully dynamic MDL data-transformation procedure that populates
   [calc].[SalesActual] from the Oracle staging tables, driven entirely by the
   existing MDL Reference Data Setup (company / team→BU / employee / product /
   brand-family source mappings). Replaces the bespoke scripts 30 & 32.

     Sales actuals : stg.FF_CustMonAnalysisGmv21   (GMV: units=ACTUAL, value=VALUE)
     Targets       : stg.TsoMonthlyTarget          (per-TSO x product monthly:
                     JANT..DECT = unit target -> TargetUnits; AJANT..ADECT = value/
                     amount target -> TargetValue. No price derivation.)
     Employees     : stg.VFfList (via ref.vEmployeeRoster) — the roster of who is on
                     each team; upserted into calc.Employee for the in-scope team(s).

   The engine itself is unchanged — this only prepares calc.SalesActual, which
   calc.usp_RunPolicy then reads.

   DYNAMIC resolution (no hardcoded policy ids / periods / codes):
     * Company  = the policy's CompanyId (must be MDL; MDM/others are refused).
     * Period   = cfg.Period dates → the (YYYYMM) month range to pull. 1 month for
                  a monthly policy, 3 for a quarter — handled automatically.
     * Teams/BUs= @BusinessUnitCodes (CSV) if given, else the policy's own BU, else
                  the business units already provisioned in the period (re-run).
     * Employee = calc.Employee.SourceTsoId  (↔ GMV/target TSOID)
     * Product  = cfg.Product.SourcePrdId    (↔ GMV/target PRDID), brand family via SourceGrpId.

   Idempotent: delete-then-insert, scoped to @PeriodId AND the in-scope employees
   only — never touches other periods, other policies, or MDM.
   ============================================================================ */
SET NOCOUNT ON;
GO

/* --- prep: make employee → TSOID reference-driven (backfill SourceTsoId from the
       GMV-/MAP- code convention where it was never set). One-time, idempotent. --- */
UPDATE calc.Employee
   SET SourceTsoId = LTRIM(RTRIM(SUBSTRING(Code, 5, 50)))
 WHERE SourceTsoId IS NULL
   AND (Code LIKE 'GMV-%' OR Code LIKE 'MAP-%');
GO

/* --- prep: backfill SourceOrgCode on any MDL BU still missing it (e.g. the GMV
       shadow BUs), derived from the VFfList TEAMID of that BU's own employees —
       only when unambiguous (all employees belong to a single team). Data-driven,
       no hardcoded team ids; idempotent. Lets the SP resolve a BU's team even
       before employees exist for a first-time build. --- */
;WITH buteam AS (
    SELECT e.PrimaryBusinessUnitId AS BuId,
           MIN(LTRIM(RTRIM(v.TEAMID)))              AS TeamId,
           COUNT(DISTINCT LTRIM(RTRIM(v.TEAMID)))   AS nTeams
    FROM calc.Employee e
    JOIN stg.VFfList v ON LTRIM(RTRIM(v.TSOID)) = LTRIM(RTRIM(e.SourceTsoId))
    WHERE e.CompanyId = (SELECT CompanyId FROM cfg.Company WHERE Code = 'MDL')
      AND e.SourceTsoId IS NOT NULL
    GROUP BY e.PrimaryBusinessUnitId
)
UPDATE bu
   SET bu.SourceOrgType = 'TEAM', bu.SourceOrgCode = bt.TeamId
FROM cfg.BusinessUnit bu
JOIN buteam bt ON bt.BuId = bu.BusinessUnitId
WHERE bu.SourceOrgCode IS NULL AND bt.nTeams = 1;
GO

CREATE OR ALTER PROCEDURE calc.usp_PopulateSalesActual_MDL
    @PolicyVersionId   INT          = NULL,  -- give this OR @PolicyCode
    @PeriodId          INT          = NULL,  -- give this OR @PeriodCode
    @BusinessUnitCodes VARCHAR(400) = NULL,  -- optional CSV of cfg.BusinessUnit.Code to scope
    @PolicyCode        VARCHAR(50)  = NULL,  -- dynamic: resolve the policy by its cfg.Policy.Code
    @PeriodCode        VARCHAR(50)  = NULL   -- dynamic: resolve the period by its cfg.Period.Code
AS
BEGIN
    SET NOCOUNT ON;

    /* -------- 0. Resolve ids from codes (fully dynamic, no hardcoded ids) ---- */
    IF @PolicyVersionId IS NULL AND @PolicyCode IS NOT NULL
    BEGIN
        -- latest Active version of the named policy (falls back to highest version)
        SELECT TOP 1 @PolicyVersionId = pv.PolicyVersionId
        FROM cfg.PolicyVersion pv
        JOIN cfg.Policy p ON p.PolicyId = pv.PolicyId
        WHERE p.Code = @PolicyCode
        ORDER BY CASE WHEN pv.Status = 'Active' THEN 0 ELSE 1 END, pv.VersionNo DESC;

        IF @PolicyVersionId IS NULL
        BEGIN RAISERROR('Policy code ''%s'' not found.', 16, 1, @PolicyCode); RETURN; END
    END

    IF @PeriodId IS NULL AND @PeriodCode IS NOT NULL
    BEGIN
        SELECT @PeriodId = PeriodId FROM cfg.Period WHERE Code = @PeriodCode;
        IF @PeriodId IS NULL
        BEGIN RAISERROR('Period code ''%s'' not found.', 16, 1, @PeriodCode); RETURN; END
    END

    IF @PolicyVersionId IS NULL
    BEGIN RAISERROR('Provide @PolicyVersionId or @PolicyCode.', 16, 1); RETURN; END
    IF @PeriodId IS NULL
    BEGIN RAISERROR('Provide @PeriodId or @PeriodCode.', 16, 1); RETURN; END

    /* -------- 1. Resolve company + policy (guard: MDL only) ------------------ */
    DECLARE @CompanyId INT, @PolicyBuId INT, @CompanyCode VARCHAR(20);
    SELECT @CompanyId = p.CompanyId, @PolicyBuId = p.BusinessUnitId
    FROM cfg.PolicyVersion pv
    JOIN cfg.Policy p ON p.PolicyId = pv.PolicyId
    WHERE pv.PolicyVersionId = @PolicyVersionId;

    IF @CompanyId IS NULL
    BEGIN RAISERROR('PolicyVersionId %d not found.', 16, 1, @PolicyVersionId); RETURN; END

    SELECT @CompanyCode = Code FROM cfg.Company WHERE CompanyId = @CompanyId;
    IF @CompanyCode <> 'MDL'
    BEGIN
        RAISERROR('This procedure is for MDL only; policy %d belongs to company ''%s''.', 16, 1, @PolicyVersionId, @CompanyCode);
        RETURN;
    END

    /* -------- 2. Resolve the period → month range (YYYYMM) ------------------- */
    DECLARE @StartDate DATE, @EndDate DATE, @PerCompany INT;
    SELECT @StartDate = StartDate, @EndDate = EndDate, @PerCompany = CompanyId
    FROM cfg.Period WHERE PeriodId = @PeriodId;

    IF @StartDate IS NULL
    BEGIN RAISERROR('PeriodId %d not found.', 16, 1, @PeriodId); RETURN; END
    IF @PerCompany <> @CompanyId
    BEGIN RAISERROR('Period %d belongs to a different company than policy %d.', 16, 1, @PeriodId, @PolicyVersionId); RETURN; END

    DECLARE @y   INT = YEAR(@StartDate);
    DECLARE @m1  INT = MONTH(@StartDate);
    DECLARE @m2  INT = MONTH(@EndDate);
    DECLARE @startKey INT = YEAR(@StartDate) * 100 + MONTH(@StartDate);
    DECLARE @endKey   INT = YEAR(@EndDate)   * 100 + MONTH(@EndDate);
    DECLARE @nMonths  INT = DATEDIFF(MONTH, @StartDate, @EndDate) + 1;   -- 3 for a quarter

    /* UCC (qualitative) windows — all derived from the period, nothing hardcoded:
         baseline month  = the month immediately BEFORE the quarter (GOLM -1 reference, e.g. Dec'25).
         prior quarter   = the @nMonths months immediately before the quarter (e.g. Oct..Dec'25),
                           whose summed monthly UCC is the GOLQ denominator.                      */
    DECLARE @baseKey    INT = YEAR(DATEADD(MONTH,-1,@StartDate))*100       + MONTH(DATEADD(MONTH,-1,@StartDate));
    DECLARE @pqStartKey INT = YEAR(DATEADD(MONTH,-@nMonths,@StartDate))*100 + MONTH(DATEADD(MONTH,-@nMonths,@StartDate));

    /* Observation window (YYYYMM), from cfg.Period.FollowUpMonthStart..End (e.g. April).
       The OB BASE is the in-quarter average monthly sales (quarter actual value / @nMonths),
       computed at insert time from #act — NOT a prior-quarter window.                       */
    DECLARE @followStartKey INT, @followEndKey INT;
    SELECT @followStartKey = CASE WHEN FollowUpMonthStart IS NULL THEN NULL
                                  ELSE YEAR(FollowUpMonthStart)*100 + MONTH(FollowUpMonthStart) END,
           @followEndKey   = CASE WHEN FollowUpMonthEnd   IS NULL THEN NULL
                                  ELSE YEAR(FollowUpMonthEnd)*100   + MONTH(FollowUpMonthEnd)   END
    FROM cfg.Period WHERE PeriodId = @PeriodId;

    /* -------- 3. Resolve the in-scope business units ------------------------- */
    DROP TABLE IF EXISTS #scope;
    CREATE TABLE #scope (BusinessUnitId INT PRIMARY KEY);

    IF @BusinessUnitCodes IS NOT NULL AND LTRIM(RTRIM(@BusinessUnitCodes)) <> ''
        INSERT #scope SELECT bu.BusinessUnitId
        FROM cfg.BusinessUnit bu
        JOIN STRING_SPLIT(@BusinessUnitCodes, ',') s ON LTRIM(RTRIM(s.value)) = bu.Code
        WHERE bu.CompanyId = @CompanyId;
    ELSE IF @PolicyBuId IS NOT NULL
        INSERT #scope VALUES (@PolicyBuId);
    ELSE
        -- company-scoped policy: re-build whatever BUs already have rows in this period
        INSERT #scope
        SELECT DISTINCT e.PrimaryBusinessUnitId
        FROM calc.SalesActual sa
        JOIN calc.Employee e ON e.EmployeeId = sa.EmployeeId
        WHERE sa.PeriodId = @PeriodId AND e.CompanyId = @CompanyId;

    IF NOT EXISTS (SELECT 1 FROM #scope)
    BEGIN
        RAISERROR('No in-scope business units resolved. Pass @BusinessUnitCodes (CSV of cfg.BusinessUnit.Code) for a first-time build.', 16, 1);
        RETURN;
    END

    /* -------- 3.5 Provision the employee roster from stg.VFfList --------------- *
       Source of truth for WHO is on the team = stg.VFfList (via ref.vEmployeeRoster).
       Resolve each in-scope BU's team (BU.SourceOrgCode, else the team of its own
       employees), then UPSERT calc.Employee from the VFfList roster for those teams:
       update identity/role/dates on existing reps, insert reps not yet present.
       Keeps calc.Employee in step with VFfList without a one-off script; idempotent.   */
    DROP TABLE IF EXISTS #teams;
    SELECT s.BusinessUnitId,
           COALESCE(bu.SourceOrgCode,
                    (SELECT TOP 1 LTRIM(RTRIM(v.TEAMID))
                       FROM calc.Employee e2
                       JOIN stg.VFfList v ON LTRIM(RTRIM(v.TSOID)) = LTRIM(RTRIM(e2.SourceTsoId))
                      WHERE e2.PrimaryBusinessUnitId = s.BusinessUnitId
                      GROUP BY LTRIM(RTRIM(v.TEAMID))
                      ORDER BY COUNT(*) DESC)) AS TeamId
    INTO #teams
    FROM #scope s
    JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = s.BusinessUnitId;

    DROP TABLE IF EXISTS #roster;
    SELECT t.BusinessUnitId AS BuId, r.SourceTsoId AS Tso,
           MAX(r.SourceEmpId) AS EmpId, LEFT(MAX(r.Name),150) AS Name,
           MAX(r.RoleId) AS RoleId, MAX(r.JoinDate) AS JoinDate, MAX(r.LeftDate) AS LeftDate,
           CAST(MAX(CAST(r.IsVacant AS INT)) AS BIT) AS IsVacant,
           LEFT(MAX(r.Territory),80) AS Territory
    INTO #roster
    FROM ref.vEmployeeRoster r
    JOIN #teams t ON t.TeamId = r.SourceTeamId
    WHERE r.CompanyCode = 'MDL' AND r.SourceTsoId IS NOT NULL
    GROUP BY t.BusinessUnitId, r.SourceTsoId;

    /* update existing reps from VFfList (EmployeeId + Code preserved; IsActive /
       ManagesTwoTeams / ReportingMieCount left as configured) */
    UPDATE e
       SET e.Name        = ro.Name,
           e.SourceEmpId = ro.EmpId,
           e.RoleId      = ISNULL(ro.RoleId, e.RoleId),
           e.JoinDate    = ro.JoinDate,
           e.LeftDate    = ro.LeftDate,
           e.IsVacant    = ro.IsVacant,
           e.Territory   = ro.Territory
    FROM calc.Employee e
    JOIN #roster ro ON ro.BuId = e.PrimaryBusinessUnitId
                   AND LTRIM(RTRIM(e.SourceTsoId)) = ro.Tso
    WHERE e.CompanyId = @CompanyId;

    /* insert reps present in VFfList but not yet in calc.Employee (EmployeeId is
       NOT identity -> assign; Code prefix derived from the BU's existing convention) */
    DECLARE @maxEmp INT = (SELECT ISNULL(MAX(EmployeeId),0) FROM calc.Employee);
    ;WITH missing AS (
        SELECT ro.*,
               ISNULL((SELECT TOP 1 LEFT(e.Code, CHARINDEX('-', e.Code))
                         FROM calc.Employee e
                        WHERE e.PrimaryBusinessUnitId = ro.BuId AND e.Code LIKE '%-%'), 'EMP-') AS Pfx
        FROM #roster ro
        WHERE NOT EXISTS (SELECT 1 FROM calc.Employee e
                          WHERE e.PrimaryBusinessUnitId = ro.BuId
                            AND LTRIM(RTRIM(e.SourceTsoId)) = ro.Tso)
    )
    INSERT calc.Employee (EmployeeId, CompanyId, Code, Name, RoleId, PrimaryBusinessUnitId,
                          ManagesTwoTeams, ReportingMieCount, JoinDate, LeftDate, IsActive, IsVacant,
                          Territory, SourceTsoId, SourceEmpId)
    SELECT @maxEmp + ROW_NUMBER() OVER (ORDER BY m.BuId, m.Tso),
           @CompanyId, LEFT(m.Pfx + m.Tso, 30), m.Name, ISNULL(m.RoleId,1), m.BuId,
           0, NULL, m.JoinDate, m.LeftDate, 1, ISNULL(m.IsVacant,0),
           m.Territory, m.Tso, m.EmpId
    FROM missing m;

    /* -------- 4. In-scope employees (by SourceTsoId) + products (by SourcePrdId) */
    DROP TABLE IF EXISTS #emp;
    SELECT e.EmployeeId, e.PrimaryBusinessUnitId AS BuId, LTRIM(RTRIM(e.SourceTsoId)) AS Tso
    INTO #emp
    FROM calc.Employee e
    JOIN #scope s ON s.BusinessUnitId = e.PrimaryBusinessUnitId
    WHERE e.CompanyId = @CompanyId AND e.SourceTsoId IS NOT NULL;

    DROP TABLE IF EXISTS #prd;
    SELECT p.ProductId, p.BusinessUnitId AS BuId, LTRIM(RTRIM(p.SourcePrdId)) AS Prd
    INTO #prd
    FROM cfg.Product p
    JOIN #scope s ON s.BusinessUnitId = p.BusinessUnitId
    WHERE p.SourcePrdId IS NOT NULL AND p.IsActive = 1;   -- deactivated products drop out of future calcs

    /* Focus-brand → source-product map for the UCC (qualitative) measure. The engine
       qualifies the QUALITATIVE tier from unique-chemist growth on the FOCUS brands only
       (cfg.BrandFamily.IsFocused=1), excluding new-launch extensions exactly like the
       quantitative focus-brand achievement. Driven by config, no hardcoded product ids.   */
    DROP TABLE IF EXISTS #fprd;
    SELECT bf.BrandFamilyId, bf.BusinessUnitId AS BuId, LTRIM(RTRIM(p.SourcePrdId)) AS Prd
    INTO #fprd
    FROM cfg.BrandFamily bf
    JOIN cfg.Product p ON p.BrandFamilyId = bf.BrandFamilyId
    JOIN #scope s      ON s.BusinessUnitId = bf.BusinessUnitId
    WHERE bf.IsFocused = 1 AND p.IsNewLaunch = 0 AND p.SourcePrdId IS NOT NULL
      AND p.IsActive = 1 AND bf.IsActive = 1;   -- deactivated focus products/families drop out of future calcs

    /* -------- 5. GMV actuals per (employee, product) for the period months --- */
    DROP TABLE IF EXISTS #act;
    SELECT e.EmployeeId, pr.ProductId, e.BuId,
           SUM(CAST(g.ACTUAL AS DECIMAL(18,4))) AS actUnits,
           SUM(CAST(g.VALUE  AS DECIMAL(18,2))) AS actValue
    INTO #act
    FROM stg.FF_CustMonAnalysisGmv21 g
    JOIN #emp e  ON e.Tso  = LTRIM(RTRIM(g.TSOID))
    JOIN #prd pr ON pr.Prd = LTRIM(RTRIM(g.PRDID)) AND pr.BuId = e.BuId
    WHERE (CAST(g.YEAR AS INT) * 100 + CAST(g.MONTH AS INT)) BETWEEN @startKey AND @endKey
    GROUP BY e.EmployeeId, pr.ProductId, e.BuId;

    /* -------- 6. Targets per (employee, product): sum the period month columns *
       Two measures, straight from stg.TsoMonthlyTarget — no derived price:
         tgtUnits = unit-target columns  JANT..DECT
         tgtValue = value/amount-target columns AJANT..ADECT
       Same month gating (@m1..@m2) so monthly and quarterly both work.             */
    DROP TABLE IF EXISTS #tgt;
    SELECT e.EmployeeId, pr.ProductId,
           CAST(SUM(
                (CASE WHEN @m1<=1  AND @m2>=1  THEN m.JANT ELSE 0 END) +
                (CASE WHEN @m1<=2  AND @m2>=2  THEN m.FEBT ELSE 0 END) +
                (CASE WHEN @m1<=3  AND @m2>=3  THEN m.MART ELSE 0 END) +
                (CASE WHEN @m1<=4  AND @m2>=4  THEN m.APRT ELSE 0 END) +
                (CASE WHEN @m1<=5  AND @m2>=5  THEN m.MAYT ELSE 0 END) +
                (CASE WHEN @m1<=6  AND @m2>=6  THEN m.JUNT ELSE 0 END) +
                (CASE WHEN @m1<=7  AND @m2>=7  THEN m.JULT ELSE 0 END) +
                (CASE WHEN @m1<=8  AND @m2>=8  THEN m.AUGT ELSE 0 END) +
                (CASE WHEN @m1<=9  AND @m2>=9  THEN m.SEPT ELSE 0 END) +
                (CASE WHEN @m1<=10 AND @m2>=10 THEN m.OCTT ELSE 0 END) +
                (CASE WHEN @m1<=11 AND @m2>=11 THEN m.NOVT ELSE 0 END) +
                (CASE WHEN @m1<=12 AND @m2>=12 THEN m.DECT ELSE 0 END)
           ) AS DECIMAL(18,4)) AS tgtUnits,
           CAST(SUM(
                (CASE WHEN @m1<=1  AND @m2>=1  THEN m.AJANT ELSE 0 END) +
                (CASE WHEN @m1<=2  AND @m2>=2  THEN m.AFEBT ELSE 0 END) +
                (CASE WHEN @m1<=3  AND @m2>=3  THEN m.AMART ELSE 0 END) +
                (CASE WHEN @m1<=4  AND @m2>=4  THEN m.AAPRT ELSE 0 END) +
                (CASE WHEN @m1<=5  AND @m2>=5  THEN m.AMAYT ELSE 0 END) +
                (CASE WHEN @m1<=6  AND @m2>=6  THEN m.AJUNT ELSE 0 END) +
                (CASE WHEN @m1<=7  AND @m2>=7  THEN m.AJULT ELSE 0 END) +
                (CASE WHEN @m1<=8  AND @m2>=8  THEN m.AAUGT ELSE 0 END) +
                (CASE WHEN @m1<=9  AND @m2>=9  THEN m.ASEPT ELSE 0 END) +
                (CASE WHEN @m1<=10 AND @m2>=10 THEN m.AOCTT ELSE 0 END) +
                (CASE WHEN @m1<=11 AND @m2>=11 THEN m.ANOVT ELSE 0 END) +
                (CASE WHEN @m1<=12 AND @m2>=12 THEN m.ADECT ELSE 0 END)
           ) AS DECIMAL(18,2)) AS tgtValue
    INTO #tgt
    FROM stg.TsoMonthlyTarget m
    JOIN #emp e  ON e.Tso  = LTRIM(RTRIM(m.TSOID))
    JOIN #prd pr ON pr.Prd = LTRIM(RTRIM(m.PRDID)) AND pr.BuId = e.BuId
    WHERE CAST(m.YEAR AS INT) = @y
    GROUP BY e.EmployeeId, pr.ProductId;

    /* -------- 7.5 Observation (follow-up) month value per (employee, product) - *
       FollowUp = GMV value in the follow-up/observation month window (e.g. April).
       The OB base (PrevQtrAvgMonthlyValue) is the in-quarter avg monthly sales and
       is set at insert time as actValue / @nMonths. The engine's OB gate then is
       obpct = SUM(FollowUp) / SUM(base) per focus brand  (= April sales / (Q1 sales/@nMonths)). */
    DROP TABLE IF EXISTS #ob;
    SELECT e.EmployeeId, pr.ProductId,
           CAST(SUM(CAST(g.VALUE AS DECIMAL(18,2))) AS DECIMAL(18,2)) AS FollowUp
    INTO #ob
    FROM stg.FF_CustMonAnalysisGmv21 g
    JOIN #emp e  ON e.Tso  = LTRIM(RTRIM(g.TSOID))
    JOIN #prd pr ON pr.Prd = LTRIM(RTRIM(g.PRDID)) AND pr.BuId = e.BuId
    WHERE (CAST(g.YEAR AS INT) * 100 + CAST(g.MONTH AS INT)) BETWEEN @followStartKey AND @followEndKey
    GROUP BY e.EmployeeId, pr.ProductId;

    /* -------- 7.6 UCC (qualitative): monthly unique-chemist counts per focus brand *
       UCC(employee, focus-brand, month) = number of DISTINCT productive chemists
       (stg.FF_CustMonAnalysisGmv21.CUSTID where SALES > 0) that the rep sold the
       brand's focus products to that month. Pulled for the prior quarter + the quarter
       (baseline month .. quarter end) so both the GOLM month-over-month gate and the
       GOLQ prior-quarter growth can be derived by the engine. SALES>0 keeps it to
       chemists with real off-take (returns-/bonus-only rows do not make a chemist "covered"). */
    DROP TABLE IF EXISTS #uccmo;
    SELECT e.EmployeeId, f.BrandFamilyId,
           DATEFROMPARTS(CAST(g.YEAR AS INT), CAST(g.MONTH AS INT), 1) AS MonthStart,
           CAST(g.YEAR AS INT) * 100 + CAST(g.MONTH AS INT)            AS mkey,
           COUNT(DISTINCT CASE WHEN g.SALES > 0 THEN g.CUSTID END)     AS UccCount
    INTO #uccmo
    FROM stg.FF_CustMonAnalysisGmv21 g
    JOIN #emp  e ON e.Tso = LTRIM(RTRIM(g.TSOID))
    JOIN #fprd f ON f.Prd = LTRIM(RTRIM(g.PRDID)) AND f.BuId = e.BuId
    WHERE (CAST(g.YEAR AS INT) * 100 + CAST(g.MONTH AS INT)) BETWEEN @pqStartKey AND @endKey
    GROUP BY e.EmployeeId, f.BrandFamilyId, g.YEAR, g.MONTH;

    /* -------- 8. Idempotent replace: delete this period's in-scope rows ------ */
    DELETE sa
    FROM calc.SalesActual sa
    JOIN #emp e ON e.EmployeeId = sa.EmployeeId
    WHERE sa.PeriodId = @PeriodId;

    DELETE um
    FROM calc.UccMonthly um
    JOIN #emp e ON e.EmployeeId = um.EmployeeId
    WHERE um.PeriodId = @PeriodId;

    DELETE up
    FROM calc.UccPriorQuarter up
    JOIN #emp e ON e.EmployeeId = up.EmployeeId
    WHERE up.PeriodId = @PeriodId;

    /* -------- 9. Insert the transformed (employee × product) matrix ---------- */
    ;WITH pair AS (
        SELECT EmployeeId, ProductId FROM #tgt
        UNION
        SELECT EmployeeId, ProductId FROM #act
    )
    INSERT calc.SalesActual (PeriodId, EmployeeId, ProductId, TargetValue, ActualValue,
                             TargetUnits, ActualUnits, DiscountPct, IsInstituteSale,
                             PrevQtrAvgMonthlyValue, FollowUpMonthValue,
                             HasPositiveGolmAllMonths, UccGolqPct, PrevQtrUnits)
    SELECT @PeriodId, x.EmployeeId, x.ProductId,
           CAST(ISNULL(t.tgtValue,0) AS DECIMAL(18,2)),   -- TargetValue: amount target (AJANT..ADECT), not units x price
           CAST(ISNULL(a.actValue,0) AS DECIMAL(18,2)),
           CAST(ISNULL(t.tgtUnits,0) AS DECIMAL(18,4)),
           CAST(ISNULL(a.actUnits,0) AS DECIMAL(18,4)),
           0, 0,
           CAST(ISNULL(a.actValue,0) / @nMonths AS DECIMAL(18,2)),  -- PrevQtrAvgMonthlyValue = in-quarter avg monthly sales (OB base)
           ISNULL(ob.FollowUp,0),                                   -- FollowUpMonthValue (observation month, e.g. April)
           0, 0, NULL
    FROM pair x
    LEFT JOIN #tgt   t  ON t.EmployeeId  = x.EmployeeId AND t.ProductId  = x.ProductId
    LEFT JOIN #act   a  ON a.EmployeeId  = x.EmployeeId AND a.ProductId  = x.ProductId
    LEFT JOIN #ob    ob ON ob.EmployeeId = x.EmployeeId AND ob.ProductId = x.ProductId
    WHERE ISNULL(t.tgtUnits,0) <> 0 OR ISNULL(a.actUnits,0) <> 0 OR ISNULL(a.actValue,0) <> 0;

    /* -------- 9.5 Insert the UCC (qualitative) rows the engine reads ---------- *
       calc.UccMonthly    : baseline month (InQuarter=0) + each in-quarter month (InQuarter=1),
                            per employee × focus brand. Drives the GOLM month-over-month gate.
       calc.UccPriorQuarter: summed monthly UCC over the prior quarter — the GOLQ denominator.  */
    INSERT calc.UccMonthly (PeriodId, EmployeeId, BrandFamilyId, MonthStart, InQuarter, UccCount)
    SELECT @PeriodId, u.EmployeeId, u.BrandFamilyId, u.MonthStart,
           CASE WHEN u.mkey >= @startKey THEN 1 ELSE 0 END, u.UccCount
    FROM #uccmo u
    WHERE u.mkey >= @baseKey;          -- baseline (quarter-1) month .. quarter end

    INSERT calc.UccPriorQuarter (PeriodId, EmployeeId, BrandFamilyId, PrevQtrUccTotal)
    SELECT @PeriodId, u.EmployeeId, u.BrandFamilyId, SUM(u.UccCount)
    FROM #uccmo u
    WHERE u.mkey BETWEEN @pqStartKey AND @baseKey   -- the prior quarter (e.g. Oct..Dec)
    GROUP BY u.EmployeeId, u.BrandFamilyId;

    /* -------- 10. Summary ---------------------------------------------------- */
    DECLARE @rows INT, @nbu INT, @uccm INT, @uccq INT;
    SELECT @nbu = COUNT(*) FROM #scope;
    SELECT @rows = COUNT(*) FROM calc.SalesActual sa JOIN #emp e ON e.EmployeeId = sa.EmployeeId WHERE sa.PeriodId = @PeriodId;
    SELECT @uccm = COUNT(*) FROM calc.UccMonthly um JOIN #emp e ON e.EmployeeId = um.EmployeeId WHERE um.PeriodId = @PeriodId;
    SELECT @uccq = COUNT(*) FROM calc.UccPriorQuarter up JOIN #emp e ON e.EmployeeId = up.EmployeeId WHERE up.PeriodId = @PeriodId;
    PRINT CONCAT('usp_PopulateSalesActual_MDL: policyVer ', @PolicyVersionId,
                 ISNULL(' ['+@PolicyCode+']',''), ', period ', @PeriodId, ISNULL(' ['+@PeriodCode+']',''),
                 ' (', CONVERT(VARCHAR(10),@StartDate,120), '..', CONVERT(VARCHAR(10),@EndDate,120), '), ',
                 @nbu, ' BU(s), ', @rows, ' SalesActual rows, ',
                 @uccm, ' UccMonthly + ', @uccq, ' UccPriorQuarter rows.');
END
GO

PRINT '34_mdl_salesactual_transform.sql applied.';
GO
