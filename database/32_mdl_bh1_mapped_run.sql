/* ============================================================================
   32_mdl_bh1_mapped_run.sql
   Prove the final objective: run the EXISTING Incentive Engine for MDL BH-1 off
   the properly MAPPED reference data from 31_reference_data_mapping.sql — with NO
   engine change. Driven by the ref.* layer instead of hardcoded values:
     * the team is resolved from cfg.BusinessUnit.SourceOrgCode (the mapped TEAMID),
       not a hardcoded CASE;
     * employees come from ref.vEmployeeRoster (real EMPID/TSOID/role/dates);
     * brand families are REAL Oracle product groups (stg.ProductGroups via PRDT),
       replacing the earlier "first token of the product name" heuristic;
     * targets from stg.TsoMonthlyTarget, actuals from GMV — joined by mapped codes.

   ISOLATED (own period 'Q1-2026-MAP' + shadow BU 'BH1M') so NO cookbook data and
   NO prior GMV build (script 30) is touched. Idempotent + GO-batched.
   ============================================================================ */
SET NOCOUNT ON;
GO

/* ------------------------------------------------------------------ *
 * BATCH 1 — idempotent cleanup + work schema                         *
 * ------------------------------------------------------------------ */
DECLARE @perId INT = (SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-MAP');
DECLARE @buId  INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code='BH1M');

IF @perId IS NOT NULL
BEGIN
    DELETE FROM audit.ExecutionLog WHERE RunId IN (SELECT RunId FROM calc.ExecutionRun WHERE PeriodId=@perId);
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

IF @buId IS NOT NULL
BEGIN
    DELETE FROM calc.Employee   WHERE PrimaryBusinessUnitId=@buId;
    DELETE FROM cfg.Product     WHERE BusinessUnitId=@buId;
    DELETE FROM cfg.BrandFamily WHERE BusinessUnitId=@buId;
END
IF @perId IS NOT NULL DELETE FROM cfg.Period WHERE PeriodId=@perId;
DELETE FROM cfg.BusinessUnit WHERE Code='BH1M';
GO

IF SCHEMA_ID('refmap') IS NULL EXEC('CREATE SCHEMA refmap');
GO
DROP TABLE IF EXISTS refmap.Tso;
DROP TABLE IF EXISTS refmap.Prd;
DROP TABLE IF EXISTS refmap.Act;
DROP TABLE IF EXISTS refmap.Tgt;
GO

/* ------------------------------------------------------------------ *
 * BATCH 2 — shadow BU (mirrors the mapped BH-1) + isolated period    *
 * ------------------------------------------------------------------ */
DECLARE @teamId VARCHAR(10) = (SELECT SourceOrgCode FROM cfg.BusinessUnit
                               WHERE CompanyId=1 AND Code='BH1');   -- mapped TEAMID ('20')
IF @teamId IS NULL
    RAISERROR('BH-1 is not mapped to a TEAMID. Run 31_reference_data_mapping.sql first.',16,1);

INSERT cfg.BusinessUnit(CompanyId, Code, Name, IsActive, SourceOrgType, SourceOrgCode)
SELECT 1,'BH1M',N'Brave Heart 1 (mapped Q1-2026)',1,'TEAM',@teamId
WHERE NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE Code='BH1M');

INSERT cfg.Period(CompanyId, PeriodType, Code, Name, StartDate, EndDate, FollowUpMonthStart, FollowUpMonthEnd)
SELECT 1,'Quarter','Q1-2026-MAP',N'Q1 2026 (reference-mapped)','2026-01-01','2026-03-31','2026-04-01','2026-04-30'
WHERE NOT EXISTS(SELECT 1 FROM cfg.Period WHERE Code='Q1-2026-MAP');
GO

/* ------------------------------------------------------------------ *
 * BATCH 3 — work tables from the mapped reference layer + staging    *
 * ------------------------------------------------------------------ */
DECLARE @bu INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code='BH1M');
DECLARE @teamId VARCHAR(10) = (SELECT SourceOrgCode FROM cfg.BusinessUnit WHERE Code='BH1M');

/* TSO roster — straight from ref.vEmployeeRoster (real identity/role/dates) */
SELECT @bu AS BU,
       r.SourceTsoId AS TSOID,
       MAX(r.SourceEmpId) AS EmpId,
       LEFT(MAX(r.Name),150) AS Name,
       MAX(r.RoleId) AS RoleId,
       MAX(r.JoinDate) AS JoinDate,
       MAX(r.LeftDate) AS LeftDate,
       CAST(MAX(CAST(r.IsVacant AS INT)) AS BIT) AS IsVacant,
       LEFT(MAX(r.Territory),80) AS Territory
INTO refmap.Tso
FROM ref.vEmployeeRoster r
WHERE r.CompanyCode='MDL' AND r.SourceTeamId=@teamId
GROUP BY r.SourceTsoId;

/* per TSO x product Q1 target units (stg.TsoMonthlyTarget) */
SELECT @bu AS BU, t.TSOID, LTRIM(RTRIM(m.PRDID)) AS PRDID,
       CAST(SUM(CAST(m.JANT AS DECIMAL(18,4))+m.FEBT+m.MART) AS DECIMAL(18,4)) AS tgtUnits
INTO refmap.Tgt
FROM stg.TsoMonthlyTarget m
JOIN refmap.Tso t ON t.TSOID=LTRIM(RTRIM(m.TSOID))
WHERE m.YEAR='2026'
GROUP BY t.TSOID, LTRIM(RTRIM(m.PRDID));

/* per TSO x product actuals (GMV) for the mapped team */
SELECT @bu AS BU, LTRIM(RTRIM(g.TSOID)) AS TSOID, LTRIM(RTRIM(g.PRDID)) AS PRDID,
       SUM(CAST(g.ACTUAL AS DECIMAL(18,4))) AS actUnits,
       SUM(CAST(g.VALUE  AS DECIMAL(18,2))) AS actValue
INTO refmap.Act
FROM stg.FF_CustMonAnalysisGmv21 g
WHERE g.YEAR='2026' AND g.MONTH IN ('01','02','03') AND LTRIM(RTRIM(g.TEAMID))=@teamId
GROUP BY LTRIM(RTRIM(g.TSOID)), LTRIM(RTRIM(g.PRDID));

/* product roster + REAL brand family (= Oracle product group) + price + team target */
;WITH prod AS (
    SELECT PRDID, SUM(actUnits) teamActUnits, SUM(actValue) teamActValue
    FROM refmap.Act GROUP BY PRDID
),
tt AS (
    SELECT PRDID, SUM(tgtUnits) teamTgtUnits FROM refmap.Tgt GROUP BY PRDID
),
gmvnm AS (
    SELECT LTRIM(RTRIM(PRDID)) PRDID, MAX(PRD) GmvName FROM stg.FF_CustMonAnalysisGmv21
    WHERE YEAR='2026' AND MONTH IN ('01','02','03') AND LTRIM(RTRIM(TEAMID))=@teamId
    GROUP BY LTRIM(RTRIM(PRDID))
)
SELECT @bu AS BU, p.PRDID,
       LEFT(ISNULL(mp.PRD, gmvnm.GmvName),150) AS PrdName,
       /* real product group as the brand family; fall back to UNGRP if delisted */
       ISNULL(LTRIM(RTRIM(mp.GRPID)),'UNGRP') AS GrpId,
       LEFT(ISNULL(gp.GRP, N'Ungrouped'),150) AS Family,
       CAST(CASE WHEN mp.MY_BRAND='Y' THEN 1 ELSE 0 END AS BIT) AS IsOwnBrand,
       p.teamActUnits, p.teamActValue,
       CAST(ISNULL(tt.teamTgtUnits,0) AS DECIMAL(18,4)) AS teamTgtUnits,
       CAST(CASE WHEN p.teamActUnits=0 THEN 0 ELSE p.teamActValue/p.teamActUnits END AS DECIMAL(18,6)) AS Price
INTO refmap.Prd
FROM prod p
JOIN gmvnm ON gmvnm.PRDID=p.PRDID
LEFT JOIN stg.Products mp ON LTRIM(RTRIM(mp.PRDID))=p.PRDID
LEFT JOIN stg.ProductGroups gp ON LTRIM(RTRIM(gp.GRPID))=LTRIM(RTRIM(mp.GRPID))
LEFT JOIN tt ON tt.PRDID=p.PRDID;
GO

/* ------------------------------------------------------------------ *
 * BATCH 4 — brand families (real groups; top-3 by target = focused), *
 *           products, employees                                      *
 * ------------------------------------------------------------------ */
DECLARE @bu INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE Code='BH1M');

;WITH fam AS (
    SELECT GrpId, MAX(Family) Family, SUM(teamTgtUnits) tgt
    FROM refmap.Prd GROUP BY GrpId
),
ranked AS (
    SELECT GrpId, Family, tgt, ROW_NUMBER() OVER (ORDER BY tgt DESC) rn FROM fam
)
INSERT cfg.BrandFamily(BusinessUnitId, Code, Name, IsFocused)
SELECT @bu, LEFT('BH1M-G'+GrpId,40), LEFT(Family,150), CASE WHEN rn<=3 THEN 1 ELSE 0 END
FROM ranked;

/* products -> their (real-group) brand family, with source linkage */
INSERT cfg.Product(BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand, IsNewLaunch, IsActive,
                   SourcePrdId, SourceGrpId)
SELECT @bu, bf.BrandFamilyId, LEFT('MAP-'+p.PRDID,50), LEFT(p.PrdName,200),
       bf.IsFocused, 0, 1, p.PRDID, NULLIF(p.GrpId,'UNGRP')
FROM refmap.Prd p
JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=@bu AND bf.Code=LEFT('BH1M-G'+p.GrpId,40);

/* employees (EmployeeId is NOT identity -> assign); carry real source codes */
DECLARE @maxEmp INT = (SELECT ISNULL(MAX(EmployeeId),0) FROM calc.Employee);
INSERT calc.Employee(EmployeeId, CompanyId, Code, Name, RoleId, PrimaryBusinessUnitId, ManagesTwoTeams,
                     ReportingMieCount, JoinDate, LeftDate, IsActive, IsVacant, Territory,
                     SourceTsoId, SourceEmpId)
SELECT @maxEmp + ROW_NUMBER() OVER (ORDER BY t.TSOID),
       1, LEFT('MAP-'+t.TSOID,30), t.Name, ISNULL(t.RoleId,1), @bu, 0, NULL,
       t.JoinDate, t.LeftDate, 1, t.IsVacant, t.Territory,
       t.TSOID, t.EmpId
FROM refmap.Tso t;
GO

/* ------------------------------------------------------------------ *
 * BATCH 5 — SalesActual (TSO x product; keep returns so it nets)     *
 * ------------------------------------------------------------------ */
DECLARE @perId INT=(SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-MAP');

;WITH pair AS (
    SELECT BU,TSOID,PRDID FROM refmap.Tgt
    UNION
    SELECT BU,TSOID,PRDID FROM refmap.Act
)
INSERT calc.SalesActual(PeriodId, EmployeeId, ProductId, TargetValue, ActualValue,
                        TargetUnits, ActualUnits, DiscountPct, IsInstituteSale,
                        PrevQtrAvgMonthlyValue, FollowUpMonthValue,
                        HasPositiveGolmAllMonths, UccGolqPct, PrevQtrUnits)
SELECT @perId, e.EmployeeId, pr.ProductId,
       CAST(ISNULL(g.tgtUnits,0)*p.Price AS DECIMAL(18,2)),
       CAST(ISNULL(a.actValue,0)         AS DECIMAL(18,2)),
       CAST(ISNULL(g.tgtUnits,0)         AS DECIMAL(18,4)),
       CAST(ISNULL(a.actUnits,0)         AS DECIMAL(18,4)),
       0,0,NULL,NULL,0,0,NULL
FROM pair x
JOIN refmap.Prd p    ON p.PRDID=x.PRDID
JOIN calc.Employee e ON e.Code='MAP-'+x.TSOID
JOIN cfg.Product pr  ON pr.Code='MAP-'+x.PRDID
LEFT JOIN refmap.Tgt g ON g.TSOID=x.TSOID AND g.PRDID=x.PRDID
LEFT JOIN refmap.Act a ON a.TSOID=x.TSOID AND a.PRDID=x.PRDID
WHERE ISNULL(g.tgtUnits,0)<>0 OR ISNULL(a.actUnits,0)<>0 OR ISNULL(a.actValue,0)<>0;
GO

/* ------------------------------------------------------------------ *
 * BATCH 6 — run the EXISTING MDL policy (MDL-QTR-2026 v1), unchanged  *
 * ------------------------------------------------------------------ */
DECLARE @perId INT=(SELECT PeriodId FROM cfg.Period WHERE Code='Q1-2026-MAP');
DECLARE @runId INT;
EXEC calc.usp_RunPolicy @PolicyVersionId=1, @PeriodId=@perId, @RunId=@runId OUTPUT;
SELECT @runId AS MappedRunId, @perId AS MappedPeriodId;
GO
