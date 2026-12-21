/* ============================================================================
   33_product_source_backfill.sql
   Correctly map cfg.Product to the Oracle masters via SourcePrdId / SourceGrpId,
   and make SourceGrpId the authoritative Product -> Brand Family (product group)
   relationship used by Reference Data Setup and the Incentive Engine.

   SourceGrpId is ALWAYS derived from stg.Products for the resolved PRDID, so a
   product's group link is guaranteed to be the real group of its PRDID.

   Mapping sources (highest confidence first), idempotent + GO-batched:
     1. Code 'GMV-<PRDID>'  (script 30)      -> PRDID embedded in the code.
     2. Code 'MAP-<PRDID>'  (script 32)      -> re-derive SourceGrpId authoritatively.
     3. Synthetic cookbook/demo SKUs         -> UNIQUE normalised-name match to an
        Oracle product WITHIN THE SAME COMPANY (ambiguous / no-match left NULL).

   Products with no real Oracle counterpart (synthetic demo/cookbook SKUs) are left
   unmapped and reported — not fabricated.
   ============================================================================ */
SET NOCOUNT ON;
GO

/* Speed up SourceGrpId filtering used by the setup dropdowns + catalog view. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_Product_SourceGrpId' AND object_id=OBJECT_ID('cfg.Product'))
    CREATE INDEX IX_Product_SourceGrpId ON cfg.Product(SourceGrpId) INCLUDE (BusinessUnitId, SourcePrdId);
GO

/* ------------------------------------------------------------------ *
 * 1 — GMV-<PRDID>: PRDID from the code; group from stg.Products       *
 * ------------------------------------------------------------------ */
UPDATE p
   SET p.SourcePrdId = LTRIM(RTRIM(sp.PRDID)),
       p.SourceGrpId = LTRIM(RTRIM(sp.GRPID))
FROM cfg.Product p
JOIN stg.Products sp ON LTRIM(RTRIM(sp.PRDID)) = SUBSTRING(p.Code,5,50)
WHERE p.Code LIKE 'GMV-%';
GO

/* ------------------------------------------------------------------ *
 * 2 — MAP-<PRDID>: keep SourcePrdId, (re)derive SourceGrpId          *
 * ------------------------------------------------------------------ */
UPDATE p
   SET p.SourcePrdId = ISNULL(p.SourcePrdId, LTRIM(RTRIM(sp.PRDID))),
       p.SourceGrpId = LTRIM(RTRIM(sp.GRPID))
FROM cfg.Product p
JOIN stg.Products sp
     ON LTRIM(RTRIM(sp.PRDID)) = ISNULL(p.SourcePrdId, SUBSTRING(p.Code,5,50))
WHERE p.Code LIKE 'MAP-%';
GO

/* ------------------------------------------------------------------ *
 * 3 — synthetic SKUs: UNIQUE normalised-name match within company    *
 * ------------------------------------------------------------------ */
;WITH norm AS (
    SELECT p.ProductId, bu.CompanyId,
           UPPER(REPLACE(REPLACE(REPLACE(p.Name,' ',''),'-',''),'.','')) nm
    FROM cfg.Product p
    JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId
    WHERE p.SourcePrdId IS NULL
),
spn AS (
    SELECT LTRIM(RTRIM(sp.PRDID)) PRDID, LTRIM(RTRIM(sp.GRPID)) GRPID, c.CompanyId,
           UPPER(REPLACE(REPLACE(REPLACE(sp.PRD,' ',''),'-',''),'.','')) nm
    FROM stg.Products sp
    JOIN stg.ProductGroups g ON LTRIM(RTRIM(g.GRPID)) = LTRIM(RTRIM(sp.GRPID))
    JOIN cfg.Company c       ON c.SourceCmpId = LTRIM(RTRIM(g.CMPID))
),
uniq AS (
    SELECT n.ProductId, MIN(s.PRDID) PRDID, MIN(s.GRPID) GRPID
    FROM norm n
    JOIN spn s ON s.CompanyId = n.CompanyId AND s.nm = n.nm
    GROUP BY n.ProductId
    HAVING COUNT(DISTINCT s.PRDID) = 1       -- unambiguous only
)
UPDATE p
   SET p.SourcePrdId = u.PRDID,
       p.SourceGrpId = u.GRPID
FROM cfg.Product p
JOIN uniq u ON u.ProductId = p.ProductId
WHERE p.SourcePrdId IS NULL;
GO

/* ------------------------------------------------------------------ *
 * 4 — integrity repair: SourceGrpId must equal the real group of the *
 *     SourcePrdId (guards against any stale/hand-set value)          *
 * ------------------------------------------------------------------ */
UPDATE p
   SET p.SourceGrpId = LTRIM(RTRIM(sp.GRPID))
FROM cfg.Product p
JOIN stg.Products sp ON LTRIM(RTRIM(sp.PRDID)) = p.SourcePrdId
WHERE p.SourcePrdId IS NOT NULL
  AND (p.SourceGrpId IS NULL OR p.SourceGrpId <> LTRIM(RTRIM(sp.GRPID)));
GO

/* ------------------------------------------------------------------ *
 * 5 — validation (PRINT only)                                        *
 * ------------------------------------------------------------------ */
DECLARE @total INT = (SELECT COUNT(*) FROM cfg.Product);
DECLARE @mapped INT = (SELECT COUNT(*) FROM cfg.Product WHERE SourcePrdId IS NOT NULL AND SourceGrpId IS NOT NULL);
PRINT CONCAT('cfg.Product mapped (SourcePrdId + SourceGrpId): ', @mapped, ' / ', @total, '.');

-- every mapped PRDID must exist in stg.Products
DECLARE @badPrd INT = (
    SELECT COUNT(*) FROM cfg.Product p
    WHERE p.SourcePrdId IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM stg.Products sp WHERE LTRIM(RTRIM(sp.PRDID)) = p.SourcePrdId));
PRINT CONCAT('Mapped products whose PRDID is NOT in stg.Products (must be 0): ', @badPrd, '.');

-- every SourceGrpId must be the real group of its SourcePrdId
DECLARE @badGrp INT = (
    SELECT COUNT(*) FROM cfg.Product p
    JOIN stg.Products sp ON LTRIM(RTRIM(sp.PRDID)) = p.SourcePrdId
    WHERE p.SourcePrdId IS NOT NULL AND p.SourceGrpId <> LTRIM(RTRIM(sp.GRPID)));
PRINT CONCAT('Mapped products whose SourceGrpId <> real group (must be 0): ', @badGrp, '.');

-- every SourceGrpId must resolve to a real product group
DECLARE @badGrpRef INT = (
    SELECT COUNT(*) FROM cfg.Product p
    WHERE p.SourceGrpId IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM stg.ProductGroups g WHERE LTRIM(RTRIM(g.GRPID)) = p.SourceGrpId));
PRINT CONCAT('Mapped products whose SourceGrpId is NOT a real group (must be 0): ', @badGrpRef, '.');

PRINT '--- Unmapped products by company (synthetic SKUs with no Oracle counterpart) ---';
DECLARE @unmapped NVARCHAR(MAX) = (
    SELECT STRING_AGG(line, ', ') FROM (
        SELECT CONCAT(co.Code, '=', COUNT(*)) line
        FROM cfg.Product p
        JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId = p.BusinessUnitId
        JOIN cfg.Company co ON co.CompanyId = bu.CompanyId
        WHERE p.SourcePrdId IS NULL
        GROUP BY co.Code) t);
PRINT ISNULL(@unmapped, '(none — all products mapped)');
PRINT '33_product_source_backfill.sql applied.';
GO
