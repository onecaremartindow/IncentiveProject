/* ============================================================================
   37_newlaunch_flag.sql
   ----------------------------------------------------------------------------
   Portfolio achievement (calc.usp_EvaluateMDL_Employee) already excludes products
   flagged cfg.Product.IsNewLaunch=1 ("Total Portfolio = ALL eligible products ...
   excluding new launches"). But the product build set IsNewLaunch=0 for everything,
   so new-launch line-extensions were wrongly counted, understating achievement
   (e.g. GMV-9500407: 97.75% incl. vs 99.02% excl.).

   Fix = reference data only (no engine change): flag the business-designated
   new-launch product groups. Maintained as an explicit, business-owned list.
   Idempotent; scoped to MDL.
   ============================================================================ */
SET NOCOUNT ON;
GO

/* Business-maintained list of MDL new-launch product groups (Oracle GRPID). */
DROP TABLE IF EXISTS #newLaunchGroups;
CREATE TABLE #newLaunchGroups (SourceGrpId VARCHAR(20) PRIMARY KEY);
INSERT #newLaunchGroups (SourceGrpId) VALUES
    ('2062'),  -- PRELIN CR
    ('2066'),  -- DOWTOR-H
    ('1937'),  -- EMPATOR-M
    ('2063');  -- EMPATOR-L

DECLARE @MdlCompanyId INT = (SELECT CompanyId FROM cfg.Company WHERE Code = 'MDL');

UPDATE p
   SET p.IsNewLaunch = 1
FROM cfg.Product p
JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId
JOIN #newLaunchGroups n  ON n.SourceGrpId = LTRIM(RTRIM(p.SourceGrpId))
WHERE bu.CompanyId = @MdlCompanyId
  AND ISNULL(p.IsNewLaunch,0) = 0;

PRINT CONCAT('37_newlaunch_flag: flagged ', @@ROWCOUNT, ' MDL product(s) as new launch.');
GO

-- verify: products per flagged group
SELECT bu.Code AS BU, p.SourceGrpId, COUNT(*) AS Products, SUM(CAST(p.IsNewLaunch AS INT)) AS NewLaunch
FROM cfg.Product p
JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId
WHERE LTRIM(RTRIM(p.SourceGrpId)) IN ('2062','2066','1937','2063')
GROUP BY bu.Code, p.SourceGrpId
ORDER BY bu.Code, p.SourceGrpId;
GO
