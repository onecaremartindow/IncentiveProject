/* ============================================================================
   36_v5_relax_observation_gate.sql
   ----------------------------------------------------------------------------
   PolicyVersion 5's quantitative components (FixedAmountValueSlab) carry
   {"requireObservation":1,"obThreshold":89.5}. The observation (OB) metric =
   FollowUpMonthValue / PrevQtrAvgMonthlyValue, neither of which exists in the
   GMV feed (no prior-quarter or follow-up-month data), so the gate fails for
   everyone and payout is 0.

   Per decision: relax the OB gate for this GMV-based evaluation by setting
   requireObservation=0 on v5's QUANT components (obThreshold/brandThreshold
   left intact). Scoped to PolicyVersion 5 only; reversible (set back to 1).
   Idempotent.
   ============================================================================ */
SET NOCOUNT ON;
GO

UPDATE c
SET c.ParamsJson = JSON_MODIFY(c.ParamsJson, '$.requireObservation', 0)
FROM cfg.PolicyComponent c
WHERE c.PolicyVersionId = 5
  AND c.ComponentType = 'FixedAmountValueSlab'
  AND TRY_CAST(JSON_VALUE(c.ParamsJson, '$.requireObservation') AS INT) = 1;

DECLARE @n INT = @@ROWCOUNT;
PRINT CONCAT('36_v5_relax_observation_gate: set requireObservation=0 on ', @n, ' v5 QUANT component(s).');
GO

SELECT ComponentId, Code, ParamsJson
FROM cfg.PolicyComponent
WHERE PolicyVersionId = 5 AND ComponentType = 'FixedAmountValueSlab'
ORDER BY ComponentId;
GO
