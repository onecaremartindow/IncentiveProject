/* ============================================================================
   31_reference_data_mapping.sql
   Reference-Data Mapping — wire the engine's cfg/calc model to the synced Oracle
   service tables (stg.*) and link them relationally BY CODE, for both companies,
   WITHOUT changing the engine (it reads cfg/calc only).

     MDM (cfg.Company 'MDM', Oracle CMPID '01') — org unit = BUSINESS UNIT,
          reference from stg.BusinessUnits (BUID).
     MDL (cfg.Company 'MDL', Oracle CMPID '02') — org unit = TEAM,
          reference from stg.Teams (TEAMID).

   Idempotent + GO-batched. Adds only nullable columns + new `ref` views, so it is
   safe to re-run and leaves existing rows, policies and results untouched.

   RELATIONSHIPS ESTABLISHED
     cfg.Company.SourceCmpId         -> stg.Companies.CMPID
     cfg.BusinessUnit.SourceOrgCode  -> stg.Teams.TEAMID (MDL) | stg.BusinessUnits.BUID (MDM)
     calc.Employee.SourceTsoId/EmpId -> stg.VFfList.TSOID / EMPID
     cfg.Product.SourcePrdId/GrpId   -> stg.Products.PRDID / stg.ProductGroups.GRPID
   Dynamic reference layer (no hardcoding) = the ref.* views below, which join
   cfg <-> stg live on these codes.
   ============================================================================ */
SET NOCOUNT ON;
GO

/* ------------------------------------------------------------------ *
 * BATCH 1 — link columns (nullable, add-if-missing: engine unaffected) *
 * ------------------------------------------------------------------ */
IF COL_LENGTH('cfg.Company','SourceCmpId')       IS NULL ALTER TABLE cfg.Company       ADD SourceCmpId   VARCHAR(2)  NULL;
GO
IF COL_LENGTH('cfg.BusinessUnit','SourceOrgType') IS NULL ALTER TABLE cfg.BusinessUnit ADD SourceOrgType VARCHAR(8)  NULL;
GO
IF COL_LENGTH('cfg.BusinessUnit','SourceOrgCode') IS NULL ALTER TABLE cfg.BusinessUnit ADD SourceOrgCode VARCHAR(10) NULL;
GO
IF COL_LENGTH('cfg.Product','SourcePrdId')       IS NULL ALTER TABLE cfg.Product       ADD SourcePrdId   VARCHAR(20) NULL;
GO
IF COL_LENGTH('cfg.Product','SourceGrpId')       IS NULL ALTER TABLE cfg.Product       ADD SourceGrpId   VARCHAR(10) NULL;
GO
IF COL_LENGTH('calc.Employee','SourceTsoId')     IS NULL ALTER TABLE calc.Employee     ADD SourceTsoId   VARCHAR(20) NULL;
GO
IF COL_LENGTH('calc.Employee','SourceEmpId')     IS NULL ALTER TABLE calc.Employee     ADD SourceEmpId   VARCHAR(20) NULL;
GO

/* ------------------------------------------------------------------ *
 * BATCH 2 — company codes (cfg.Company -> Oracle CMPID)               *
 *   MDL = '02' (Martin Dow Limited) ; MDM = '01' (Martin Dow Marker)  *
 * ------------------------------------------------------------------ */
UPDATE cfg.Company SET SourceCmpId = '02' WHERE Code = 'MDL';
UPDATE cfg.Company SET SourceCmpId = '01' WHERE Code = 'MDM';
GO

/* ------------------------------------------------------------------ *
 * BATCH 3 — MDL business units <-> Oracle TEAMID (13 cookbook teams)  *
 *   Deterministic (cfgCode -> TEAMID) override. Unmatched cfg teams   *
 *   (e.g. CB = Gilgit-Baltistan, not in current roster; BH1G/BH2G     *
 *   GMV shadow BUs) are intentionally left unlinked and reported.     *
 * ------------------------------------------------------------------ */
DECLARE @mdl INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDL');

;WITH map(cfgCode, TeamId) AS (
    SELECT * FROM (VALUES
        ('BH1','20'), ('BH2','32'), ('KN','26'),  ('AVG2','28'), ('AG','21'),
        ('GL','24'),  ('TG1','27'), ('TGM','30'), ('TGT','42'),  ('TTF','35'),
        ('TGS','22'), ('IB','29'),  ('SP','23')
    ) v(cfgCode, TeamId)
)
UPDATE bu
   SET bu.SourceOrgType = 'TEAM',
       bu.SourceOrgCode = m.TeamId
FROM cfg.BusinessUnit bu
JOIN map m ON m.cfgCode = bu.Code
WHERE bu.CompanyId = @mdl;
GO

/* ------------------------------------------------------------------ *
 * BATCH 4 — MDM business units <-> Oracle BUID                        *
 *   Link existing D&C (BUID 01) + add the remaining active CMPID-01   *
 *   BUs from stg.BusinessUnits as reference rows (no policy created). *
 * ------------------------------------------------------------------ */
DECLARE @mdm INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');

-- Link the pre-existing D&C BU to Oracle BUID 01 (Diabetes & Cardio).
UPDATE cfg.BusinessUnit
   SET SourceOrgType = 'BU', SourceOrgCode = '01'
 WHERE CompanyId = @mdm AND Code = 'D&C';

-- Add every other active MDM (CMPID 01) business unit as reference data.
INSERT cfg.BusinessUnit (CompanyId, Code, Name, IsActive, SourceOrgType, SourceOrgCode)
SELECT @mdm,
       LEFT('MDM-BU' + LTRIM(RTRIM(b.BUID)), 30),
       LEFT(b.BU, 150),
       CASE WHEN b.ACTIVE = 'Y' THEN 1 ELSE 0 END,
       'BU',
       LTRIM(RTRIM(b.BUID))
FROM stg.BusinessUnits b
WHERE LTRIM(RTRIM(b.CMPID)) = '01'
  AND NOT EXISTS (
        SELECT 1 FROM cfg.BusinessUnit x
         WHERE x.CompanyId = @mdm
           AND x.SourceOrgType = 'BU'
           AND x.SourceOrgCode = LTRIM(RTRIM(b.BUID)));
GO

/* ------------------------------------------------------------------ *
 * BATCH 5 — dynamic reference layer: the `ref` views                 *
 * ------------------------------------------------------------------ */
IF SCHEMA_ID('ref') IS NULL EXEC('CREATE SCHEMA ref');
GO

/* cfg business unit  <->  its Oracle org row (team or BU) */
CREATE OR ALTER VIEW ref.vBusinessUnitMap AS
SELECT  bu.BusinessUnitId,
        bu.CompanyId,
        co.Code              AS CompanyCode,
        bu.Code              AS CfgCode,
        bu.Name              AS CfgName,
        bu.SourceOrgType,
        bu.SourceOrgCode,
        src.SourceName,
        src.SourceManager,
        src.SourceActive
FROM cfg.BusinessUnit bu
JOIN cfg.Company co ON co.CompanyId = bu.CompanyId
OUTER APPLY (
    SELECT TOP 1 SourceName, SourceManager, SourceActive
    FROM (
        SELECT t.TEAMNAME AS SourceName, t.TMANAGER AS SourceManager,
               CAST(1 AS BIT) AS SourceActive
        FROM stg.Teams t
        WHERE bu.SourceOrgType = 'TEAM' AND LTRIM(RTRIM(t.TEAMID)) = bu.SourceOrgCode
        UNION ALL
        SELECT b.BU, b.BMANAGER, CASE WHEN b.ACTIVE='Y' THEN 1 ELSE 0 END
        FROM stg.BusinessUnits b
        WHERE bu.SourceOrgType = 'BU' AND LTRIM(RTRIM(b.BUID)) = bu.SourceOrgCode
              AND LTRIM(RTRIM(b.CMPID)) = co.SourceCmpId
    ) s
) src;
GO

/* field-force roster (one row per TSO) resolved to cfg Company/BU/Role.
   MDL resolves by TEAMID, MDM by BUID; field reps map to TM (MDL) / MIE (MDM). */
CREATE OR ALTER VIEW ref.vEmployeeRoster AS
SELECT  co.CompanyId,
        co.Code                               AS CompanyCode,
        LTRIM(RTRIM(v.CMPID))                 AS SourceCmpId,
        LTRIM(RTRIM(v.TSOID))                 AS SourceTsoId,
        LTRIM(RTRIM(v.EMPID))                 AS SourceEmpId,
        v.TSO                                 AS Name,
        LTRIM(RTRIM(v.TEAMID))                AS SourceTeamId,
        LTRIM(RTRIM(v.BUID))                  AS SourceBuId,
        bu.BusinessUnitId,
        bu.Code                               AS BuCode,
        r.RoleId,
        r.Code                                AS RoleCode,
        CAST(v.TSODOJ AS DATE)                AS JoinDate,
        CAST(v.EDOR   AS DATE)                AS LeftDate,
        LEFT(v.TERCODE, 80)                   AS Territory,
        CAST(CASE WHEN v.TSODOJ IS NULL OR v.TSO LIKE '%acant%' THEN 1 ELSE 0 END AS BIT) AS IsVacant,
        CAST(CASE WHEN v.TSOACTIVE = 'Y' THEN 1 ELSE 0 END AS BIT) AS IsActive
FROM stg.VFfList v
JOIN cfg.Company co
      ON co.SourceCmpId = LTRIM(RTRIM(v.CMPID))
LEFT JOIN cfg.BusinessUnit bu
      ON bu.CompanyId = co.CompanyId
     AND bu.SourceOrgType = CASE WHEN co.Code = 'MDL' THEN 'TEAM' ELSE 'BU' END
     AND bu.SourceOrgCode = CASE WHEN co.Code = 'MDL' THEN LTRIM(RTRIM(v.TEAMID)) ELSE LTRIM(RTRIM(v.BUID)) END
LEFT JOIN cfg.Role r
      ON r.CompanyId = co.CompanyId
     AND r.Code = CASE WHEN co.Code = 'MDL' THEN 'TM' ELSE 'MIE' END;
GO

/* product catalog: Oracle PRDT -> GRP (BUID) -> cfg business unit,
   with the cfg.Product link where one has been materialised. */
CREATE OR ALTER VIEW ref.vProductCatalog AS
SELECT  co.CompanyId,
        co.Code                              AS CompanyCode,
        bu.BusinessUnitId,
        bu.Code                              AS BuCode,
        LTRIM(RTRIM(p.PRDID))                AS SourcePrdId,
        p.PRD                                AS ProductName,
        LTRIM(RTRIM(p.GRPID))                AS SourceGrpId,
        g.GRP                                AS GroupName,
        CAST(CASE WHEN p.MY_BRAND = 'Y' THEN 1 ELSE 0 END AS BIT) AS IsOwnBrand,
        CAST(CASE WHEN p.ACTIVE  = 'Y' THEN 1 ELSE 0 END AS BIT) AS IsActive,
        cp.ProductId                         AS CfgProductId
FROM stg.Products p
JOIN stg.ProductGroups g ON LTRIM(RTRIM(g.GRPID)) = LTRIM(RTRIM(p.GRPID))
JOIN cfg.BusinessUnit bu ON bu.SourceOrgType = 'BU' AND bu.SourceOrgCode = LTRIM(RTRIM(g.BUID))
JOIN cfg.Company co      ON co.CompanyId = bu.CompanyId
LEFT JOIN cfg.Product cp ON cp.BusinessUnitId = bu.BusinessUnitId
                        AND cp.SourcePrdId    = LTRIM(RTRIM(p.PRDID));
GO

/* ------------------------------------------------------------------ *
 * BATCH 6 — validation (PRINT only; non-fatal)                       *
 * ------------------------------------------------------------------ */
DECLARE @mdlId INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @mdmId INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');

DECLARE @mdlLinked INT = (SELECT COUNT(*) FROM cfg.BusinessUnit WHERE CompanyId=@mdlId AND SourceOrgCode IS NOT NULL);
DECLARE @mdmLinked INT = (SELECT COUNT(*) FROM cfg.BusinessUnit WHERE CompanyId=@mdmId AND SourceOrgCode IS NOT NULL);
PRINT CONCAT('MDL cfg BUs linked to a TEAMID : ', @mdlLinked, ' (expected 13).');
PRINT CONCAT('MDM cfg BUs linked to a BUID   : ', @mdmLinked, '.');

PRINT '--- cfg BUs with NO source link (expected: CB + BH1G/BH2G shadow) ---';
DECLARE @unmapped NVARCHAR(MAX) = (
    SELECT STRING_AGG(CONCAT(co.Code,'/',bu.Code), ', ')
    FROM cfg.BusinessUnit bu JOIN cfg.Company co ON co.CompanyId=bu.CompanyId
    WHERE bu.SourceOrgCode IS NULL AND bu.IsActive=1);
PRINT ISNULL(@unmapped, '(none)');

PRINT '--- stg.Teams (MDL roster) with NO cfg business unit (reported, not inserted) ---';
DECLARE @extraTeams NVARCHAR(MAX) = (
    SELECT STRING_AGG(CONCAT(td.TEAMID,'=',td.TEAMNAME), ', ')
    FROM (SELECT DISTINCT LTRIM(RTRIM(v.TEAMID)) TEAMID, t.TEAMNAME
          FROM stg.VFfList v JOIN stg.Teams t ON LTRIM(RTRIM(t.TEAMID))=LTRIM(RTRIM(v.TEAMID))
          WHERE LTRIM(RTRIM(v.CMPID))='02') td
    WHERE NOT EXISTS (SELECT 1 FROM cfg.BusinessUnit bu
                      WHERE bu.SourceOrgType='TEAM' AND bu.SourceOrgCode=td.TEAMID));
PRINT ISNULL(@extraTeams, '(none)');

DECLARE @rosterTot INT = (SELECT COUNT(DISTINCT CONCAT(SourceCmpId,'|',SourceTsoId)) FROM ref.vEmployeeRoster);
DECLARE @rosterRes INT = (SELECT COUNT(DISTINCT CONCAT(SourceCmpId,'|',SourceTsoId)) FROM ref.vEmployeeRoster WHERE BusinessUnitId IS NOT NULL);
PRINT CONCAT('ref.vEmployeeRoster: ', @rosterRes, ' / ', @rosterTot, ' distinct TSOs resolve to a cfg business unit.');

DECLARE @catMDM INT = (SELECT COUNT(*) FROM ref.vProductCatalog WHERE CompanyCode='MDM');
PRINT CONCAT('ref.vProductCatalog: ', @catMDM, ' MDM products resolved via PRDT->GRP->BU.');
PRINT '31_reference_data_mapping.sql applied.';
GO
