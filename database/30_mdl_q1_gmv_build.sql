/* ============================================================================
   30_mdl_q1_gmv_build.sql
   MDL Quarterly Incentive Calculation for Q1 2026 (BH-1 & BH-2) from Oracle GMV
   staging, executed on the EXISTING active policy MDL-QTR-2026 v1 (PolicyVersionId=1).

   OPTION A build (user-approved) - stated assumptions, fully ISOLATED so that NO
   existing cookbook data (BU1/BU2, periods 5/9, their employees/products/brands/
   results) is modified. Reuses the active policy's components, slab sets, slabs,
   eligibility (95%), multipliers, role groups and disqualification rules unchanged.

   ---------------------------------------------------------------------------
   STATED ASSUMPTIONS (documented; see also the report to the user)
   A1 ISOLATION  : new period 'Q1-2026-GMV' + two new business units 'BH1G'/'BH2G'
                   (= BH-1/BH-2 sourced from GMV). Policy config is shared & untouched.
   A2 EMPLOYEES  : one per (team,TSOID) in GMV Q1; identity/JoinDate(TSODOJ)/
                   LeftDate(EDOR)/active from VFfList (joined on TSOID), name falls
                   back to GMV TSO. Every TSO = TM role (RoleGroup 1); ManagesTwoTeams=0
                   (GMV feed carries field reps only, no FM/SM earners). A territory
                   with no joining date / name containing 'vacant' => IsVacant=1.
   A3 PRODUCTS   : one per PRDID in GMV Q1 for the team; IsNewLaunch=0 (no launch flag
                   in GMV).
   A4 BRANDS     : brand family = first token of the product name (DUVEL, DOWTOR,
                   PRELIN, ...). IsFocused = the top-3 families by Q1 target units per
                   BU (the quant/qual tiers are built around exactly 3 focused brands).
   A5 TARGETS    : PRIMARY SOURCE = stg.TsoMonthlyTarget (Oracle SAS.TSO_MONTHLY_TARGET),
                   a real per-TSO x per-product monthly UNIT target. Q1 target units per
                   (TSOID,PRDID) = SUM(JANT+FEBT+MART) for YEAR=2026 (summed over SALETYPEID).
                   Joins directly on TSOID+PRDID (all 142 BH1/BH2 TSOs covered; ~99% of
                   actual pairs have a target). No distributor allocation / share-weighting
                   is used any more (DSTB_MONTHLY_TARGET discontinued). Value basis:
                   realized price = teamProductValue/teamProductUnits (GMV);
                   TargetValue = tgtUnits x price; ActualValue = GMV VALUE.
   A6 QUAL/UCC   : GMV/TsoCalls provide NO per-focused-brand unique-chemist counts and
                   no prior-quarter UCC baseline, so the qualitative (UCC GOLM/GOLQ)
                   component is NOT computable from source. Legacy flags are set to
                   non-qualifying => Qual = 0 for everyone (reported as unavailable, NOT
                   fabricated). Quantitative IS computed from real target/actual.
   A7 OBSERVATION: v1 quant has no requireObservation; qual is 0 anyway => follow-up
                   month values left NULL.
   A8 DISQUAL    : real VFfList dates drive LeftDuringQuarter (EDOR) and JoinedAfterCutoff
                   (TSODOJ > 10-Mar for a quarter); vacant territories => VacantTerritory.
                   No manual flags / SFE / payroll rows are created.
   ============================================================================ */

SET NOCOUNT ON;
GO

/* ------------------------------------------------------------------ *
 * BATCH 1 - idempotent cleanup of any prior GMV build + work schema  *
 * ------------------------------------------------------------------ */
DECLARE @perId INT = (SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-GMV');
DECLARE @bu TABLE (Id INT);
INSERT @bu SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code IN ('BH1G','BH2G');

IF @perId IS NOT NULL
BEGIN
    DELETE FROM audit.ExecutionLog
      WHERE RunId IN (SELECT RunId FROM calc.ExecutionRun WHERE PeriodId=@perId);
    DELETE d FROM calc.CalculationResultDetail d
      JOIN calc.CalculationResult r ON r.ResultId=d.ResultId
      JOIN calc.ExecutionRun run ON run.RunId=r.RunId WHERE run.PeriodId=@perId;
    DELETE r FROM calc.CalculationResult r
      JOIN calc.ExecutionRun run ON run.RunId=r.RunId WHERE run.PeriodId=@perId;
    DELETE FROM calc.ExecutionRun WHERE PeriodId=@perId;
    DELETE FROM calc.UccMonthly WHERE PeriodId=@perId;
    DELETE FROM calc.UccPriorQuarter WHERE PeriodId=@perId;
    DELETE FROM calc.SalesActual WHERE PeriodId=@perId;
    DELETE FROM calc.EmployeeDisqualification WHERE PeriodId=@perId;
    DELETE FROM calc.EmployeeSfe WHERE PeriodId=@perId;
    DELETE FROM calc.EmployeePayroll WHERE PeriodId=@perId;
END

DELETE FROM calc.Employee       WHERE PrimaryBusinessUnitId IN (SELECT Id FROM @bu);
DELETE FROM cfg.Product         WHERE BusinessUnitId        IN (SELECT Id FROM @bu);
DELETE FROM cfg.BrandFamily     WHERE BusinessUnitId        IN (SELECT Id FROM @bu);
IF @perId IS NOT NULL DELETE FROM cfg.Period WHERE PeriodId=@perId;
DELETE FROM cfg.BusinessUnit     WHERE Code IN ('BH1G','BH2G');
GO

IF SCHEMA_ID('gmvq1') IS NULL EXEC('CREATE SCHEMA gmvq1');
GO
DROP TABLE IF EXISTS gmvq1.Tso;
DROP TABLE IF EXISTS gmvq1.Prd;
DROP TABLE IF EXISTS gmvq1.Act;
DROP TABLE IF EXISTS gmvq1.Tgt;
GO

/* ------------------------------------------------------------------ *
 * BATCH 2 - business units + period                                  *
 * ------------------------------------------------------------------ */
INSERT cfg.BusinessUnit(CompanyId, Code, Name, IsActive)
SELECT 1,'BH1G',N'Brave Heart 1 (GMV Q1-2026)',1
WHERE NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE Code='BH1G');
INSERT cfg.BusinessUnit(CompanyId, Code, Name, IsActive)
SELECT 1,'BH2G',N'Brave Heart 2 (GMV Q1-2026)',1
WHERE NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE Code='BH2G');

INSERT cfg.Period(CompanyId, PeriodType, Code, Name, StartDate, EndDate, FollowUpMonthStart, FollowUpMonthEnd)
SELECT 1,'Quarter','Q1-2026-GMV',N'Q1 2026 (GMV sourced)','2026-01-01','2026-03-31','2026-04-01','2026-04-30'
WHERE NOT EXISTS(SELECT 1 FROM cfg.Period WHERE Code='Q1-2026-GMV');
GO

/* ------------------------------------------------------------------ *
 * BATCH 3 - work tables from staging                                 *
 *   Team 20 -> BH1G, Team 32 -> BH2G                                 *
 * ------------------------------------------------------------------ */
DECLARE @bh1 INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code='BH1G');
DECLARE @bh2 INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code='BH2G');

/* --- TSO roster (identity / join+left dates / vacancy from VFfList) --- */
;WITH tso AS (
    SELECT g.TEAMID, LTRIM(RTRIM(g.TSOID)) AS TSOID,
           CASE g.TEAMID WHEN '20' THEN @bh1 ELSE @bh2 END AS BU,
           MAX(g.TSO) AS GmvName
    FROM stg.FF_CustMonAnalysisGmv21 g
    WHERE g.YEAR='2026' AND g.MONTH IN ('01','02','03') AND g.TEAMID IN ('20','32')
    GROUP BY g.TEAMID, LTRIM(RTRIM(g.TSOID))
)
SELECT t.BU, t.TSOID,
       LEFT(ISNULL(v.TSO, t.GmvName), 150)                               AS Name,
       CAST(v.TSODOJ AS DATE)                                            AS JoinDate,
       CAST(v.EDOR   AS DATE)                                            AS LeftDate,
       CAST(CASE WHEN v.TSODOJ IS NULL
                  OR ISNULL(v.TSO,t.GmvName) LIKE '%acant%' THEN 1 ELSE 0 END AS BIT) AS IsVacant,
       LEFT(ISNULL(NULLIF(LEFT(t.GmvName, CHARINDEX(' ', t.GmvName+' ')-1),''),
                   t.TSOID), 100)                                        AS Territory
INTO gmvq1.Tso
FROM tso t
LEFT JOIN (SELECT TSOID, MAX(TSO) TSO, MAX(TSODOJ) TSODOJ, MAX(EDOR) EDOR
           FROM stg.VFfList GROUP BY TSOID) v ON v.TSOID=t.TSOID;

/* --- per TSO x product Q1 TARGET units (PRIMARY: stg.TsoMonthlyTarget) --- */
SELECT t.BU, t.TSOID, LTRIM(RTRIM(m.PRDID)) AS PRDID,
       CAST(SUM(CAST(m.JANT AS DECIMAL(18,4))+m.FEBT+m.MART) AS DECIMAL(18,4)) AS tgtUnits
INTO gmvq1.Tgt
FROM stg.TsoMonthlyTarget m
JOIN gmvq1.Tso t ON t.TSOID=LTRIM(RTRIM(m.TSOID))
WHERE m.YEAR='2026'
GROUP BY t.BU, t.TSOID, LTRIM(RTRIM(m.PRDID));

/* --- per TSO x product actuals (units + value) from GMV --- */
SELECT CASE g.TEAMID WHEN '20' THEN @bh1 ELSE @bh2 END AS BU,
       LTRIM(RTRIM(g.TSOID)) AS TSOID, LTRIM(RTRIM(g.PRDID)) AS PRDID,
       SUM(CAST(g.ACTUAL AS DECIMAL(18,4))) AS actUnits,
       SUM(CAST(g.VALUE  AS DECIMAL(18,2))) AS actValue
INTO gmvq1.Act
FROM stg.FF_CustMonAnalysisGmv21 g
WHERE g.YEAR='2026' AND g.MONTH IN ('01','02','03') AND g.TEAMID IN ('20','32')
GROUP BY g.TEAMID, LTRIM(RTRIM(g.TSOID)), LTRIM(RTRIM(g.PRDID));

/* --- product roster (from GMV) + brand family + realized price + team target units --- */
;WITH prod AS (
    SELECT BU, PRDID, SUM(actUnits) AS teamActUnits, SUM(actValue) AS teamActValue
    FROM gmvq1.Act GROUP BY BU, PRDID
),
nm AS (
    SELECT LTRIM(RTRIM(g.PRDID)) AS PRDID, MAX(g.PRD) AS PrdName FROM stg.FF_CustMonAnalysisGmv21 g
    WHERE g.YEAR='2026' AND g.MONTH IN ('01','02','03') AND g.TEAMID IN ('20','32')
    GROUP BY LTRIM(RTRIM(g.PRDID))
),
tt AS (
    SELECT BU, PRDID, SUM(tgtUnits) AS teamTgtUnits FROM gmvq1.Tgt GROUP BY BU, PRDID
)
SELECT p.BU, p.PRDID, LEFT(nm.PrdName,150) AS PrdName,
       LTRIM(RTRIM(LEFT(nm.PrdName, CHARINDEX(' ', nm.PrdName+' ')-1))) AS Family,
       p.teamActUnits, p.teamActValue,
       CAST(ISNULL(tt.teamTgtUnits,0) AS DECIMAL(18,4)) AS teamTgtUnits,
       CAST(CASE WHEN p.teamActUnits=0 THEN 0 ELSE p.teamActValue/p.teamActUnits END
            AS DECIMAL(18,6)) AS Price
INTO gmvq1.Prd
FROM prod p
JOIN nm ON nm.PRDID=p.PRDID
LEFT JOIN tt ON tt.BU=p.BU AND tt.PRDID=p.PRDID;
GO

/* ------------------------------------------------------------------ *
 * BATCH 4 - brand families, products, employees                      *
 * ------------------------------------------------------------------ */
/* Brand families (distinct per BU) with top-3-by-target-units focused */
;WITH fam AS (
    SELECT BU, Family, SUM(teamTgtUnits) AS tgt
    FROM gmvq1.Prd GROUP BY BU, Family
),
ranked AS (
    SELECT BU, Family, tgt, ROW_NUMBER() OVER (PARTITION BY BU ORDER BY tgt DESC) AS rn
    FROM fam
)
INSERT cfg.BrandFamily(BusinessUnitId, Code, Name, IsFocused)
SELECT BU,
       LEFT(CONCAT('GMV', BU, '-', REPLACE(Family,' ','_')), 40),
       LEFT(Family,150),
       CASE WHEN rn<=3 THEN 1 ELSE 0 END
FROM ranked;

/* Products -> their brand family */
INSERT cfg.Product(BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand, IsNewLaunch, IsActive)
SELECT p.BU, bf.BrandFamilyId, LEFT('GMV-'+p.PRDID,40), LEFT(p.PrdName,150),
       bf.IsFocused, 0, 1
FROM gmvq1.Prd p
JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=p.BU AND bf.Name=p.Family;

/* Employees (all TM = RoleId 1). EmployeeId is NOT an identity column -> assign. */
DECLARE @maxEmp INT = (SELECT ISNULL(MAX(EmployeeId),0) FROM calc.Employee);
INSERT calc.Employee(EmployeeId, CompanyId, Code, Name, RoleId, PrimaryBusinessUnitId, ManagesTwoTeams,
                     ReportingMieCount, JoinDate, LeftDate, IsActive, IsVacant, Territory)
SELECT @maxEmp + ROW_NUMBER() OVER (ORDER BY t.BU, t.TSOID),
       1, LEFT('GMV-'+t.TSOID,40), t.Name, 1, t.BU, 0, NULL,
       t.JoinDate, t.LeftDate, 1, t.IsVacant, t.Territory
FROM gmvq1.Tso t;
GO

/* ------------------------------------------------------------------ *
 * BATCH 5 - SalesActual (TSO x product matrix, weight-allocated tgt)  *
 * ------------------------------------------------------------------ */
DECLARE @perId INT=(SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-GMV');

/* one row per (TSO,product) that has a real target OR an actual; restricted to the
   GMV product roster (join to gmvq1.Prd supplies the realized price & the Product row). */
;WITH pair AS (
    SELECT BU, TSOID, PRDID FROM gmvq1.Tgt
    UNION
    SELECT BU, TSOID, PRDID FROM gmvq1.Act
)
INSERT calc.SalesActual(PeriodId, EmployeeId, ProductId, TargetValue, ActualValue,
                        TargetUnits, ActualUnits, DiscountPct, IsInstituteSale,
                        PrevQtrAvgMonthlyValue, FollowUpMonthValue,
                        HasPositiveGolmAllMonths, UccGolqPct, PrevQtrUnits)
SELECT @perId, e.EmployeeId, pr.ProductId,
       CAST(ISNULL(g.tgtUnits,0) * p.Price AS DECIMAL(18,2)) AS TargetValue,
       CAST(ISNULL(a.actValue,0)           AS DECIMAL(18,2)) AS ActualValue,
       CAST(ISNULL(g.tgtUnits,0)           AS DECIMAL(18,4)) AS TargetUnits,
       CAST(ISNULL(a.actUnits,0)           AS DECIMAL(18,4)) AS ActualUnits,
       0, 0, NULL, NULL,
       0 /*GOLM not computable*/, 0 /*GOLQ not computable*/, NULL
FROM pair x
JOIN gmvq1.Prd p      ON p.BU=x.BU AND p.PRDID=x.PRDID
JOIN calc.Employee e  ON e.Code='GMV-'+x.TSOID
JOIN cfg.Product pr   ON pr.Code='GMV-'+x.PRDID
LEFT JOIN gmvq1.Tgt g ON g.BU=x.BU AND g.TSOID=x.TSOID AND g.PRDID=x.PRDID
LEFT JOIN gmvq1.Act a ON a.BU=x.BU AND a.TSOID=x.TSOID AND a.PRDID=x.PRDID
/* keep any pair with a target OR any actual movement (incl. negative returns) */
WHERE ISNULL(g.tgtUnits,0) <> 0 OR ISNULL(a.actUnits,0) <> 0 OR ISNULL(a.actValue,0) <> 0;
GO

/* ------------------------------------------------------------------ *
 * BATCH 6 - execute the EXISTING active policy (MDL-QTR-2026 v1)      *
 * ------------------------------------------------------------------ */
DECLARE @perId INT=(SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-GMV');
DECLARE @pv INT=1;  -- MDL-QTR-2026 v1
DECLARE @runId INT;
EXEC calc.usp_RunPolicy @PolicyVersionId=@pv, @PeriodId=@perId, @RunId=@runId OUTPUT;
SELECT @runId AS GmvRunId, @perId AS GmvPeriodId;
GO
