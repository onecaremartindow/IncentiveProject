/* ============================================================================
   35_v5_focusedbrand_qualifier_backfill.sql
   ----------------------------------------------------------------------------
   PolicyVersion 5 (MDL-QTR-2026 VersionNo 2) was cloned/revised but its
   cfg.FocusedBrandQualifier rows were never populated, so every eligible rep
   scores 0 focused brands -> FocusedBrandQualifier NULL -> no slab tier
   (ONE/TWO/ALL_THREE) matches -> payout 0.

   Fix: mirror PolicyVersion 1's qualifier rows onto PolicyVersion 5's
   matching components (same brand families + same ThresholdMetric), overriding
   ONLY the ThresholdValue from v5's own component ParamsJson.brandThreshold
   (QUANT 94.5, QUAL 14.5). Idempotent; touches only v5; no other policy/version.
   ============================================================================ */
SET NOCOUNT ON;
GO

DECLARE @targetVersion INT = 5, @sourceVersion INT = 1;

INSERT cfg.FocusedBrandQualifier (ComponentId, BrandFamilyId, ThresholdMetric, ThresholdValue)
SELECT  v5.ComponentId,
        q1.BrandFamilyId,
        q1.ThresholdMetric,                                                   -- metric copied from v1 (BrandValueAchPct / UccGolqPct)
        CAST(JSON_VALUE(v5.ParamsJson, '$.brandThreshold') AS DECIMAL(9,2))    -- threshold driven by v5's own config intent
FROM        cfg.PolicyComponent       v5
JOIN        cfg.PolicyComponent       v1 ON v1.PolicyVersionId = @sourceVersion AND v1.Code = v5.Code
JOIN        cfg.FocusedBrandQualifier q1 ON q1.ComponentId = v1.ComponentId
WHERE       v5.PolicyVersionId = @targetVersion
  AND       JSON_VALUE(v5.ParamsJson, '$.brandThreshold') IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM cfg.FocusedBrandQualifier q
                  WHERE q.ComponentId = v5.ComponentId AND q.BrandFamilyId = q1.BrandFamilyId);

DECLARE @ins INT = @@ROWCOUNT;
PRINT CONCAT('35_v5_focusedbrand_qualifier_backfill: inserted ', @ins, ' qualifier row(s) into PolicyVersion 5.');
GO

-- verify
SELECT pc.Code, COUNT(*) AS QualRows, MIN(q.ThresholdMetric) AS Metric, MIN(q.ThresholdValue) AS Threshold
FROM cfg.FocusedBrandQualifier q
JOIN cfg.PolicyComponent pc ON pc.ComponentId = q.ComponentId
WHERE pc.PolicyVersionId = 5
GROUP BY pc.Code ORDER BY pc.Code;
GO
