/*====================================================================================
  24_seed_disqualification_rules.sql
  ------------------------------------------------------------------------------------
  Writes the cookbook "Disqualifications (All Teams)" criteria into the rule set of
  EVERY existing company-1 policy version, as declarative cfg.RuleDef rows the engine
  (calc.fn_Disqualified, script 23) already understands.

  The rules are the centralised common set; they are added per policy version so each
  policy keeps full freedom to edit / remove its own copy in the Policy Builder.

  Frequency-aware:
    Monthly   policies get: LeftDuringMonth, JoinedAfterCutoff, ManualDisqualification
    Quarterly policies get: LeftDuringQuarter, JoinedAfterCutoff, ManualDisqualification,
                            FollowUpVsPrevQtrAvgPct (observation month >= 90%)
  De-duplicated: a rule is only inserted when the version does not already have that
  MetricCode (so the existing LeftDuring* rows are never doubled). Every insert is logged
  to audit.ConfigHistory. Idempotent - re-running inserts nothing new.
====================================================================================*/
USE IncentiveEngine;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

DECLARE @std TABLE (
    MetricCode VARCHAR(60), RuleType VARCHAR(40), RuleScope VARCHAR(30),
    Operator VARCHAR(10), Threshold DECIMAL(18,4), Effect VARCHAR(30),
    Descr NVARCHAR(300), Freq VARCHAR(20)  -- NULL = any frequency
);
INSERT INTO @std (MetricCode, RuleType, RuleScope, Operator, Threshold, Effect, Descr, Freq) VALUES
 ('ManualDisqualification','Disqualification','Employee','=',1,'DisqualifyAll',
  N'False reporting / stock dumping / fake orders, or management decision (sole discretion): incentive cancelled when an admin flags the employee for the period (calc.EmployeeDisqualification).', NULL),
 ('JoinedAfterCutoff','Disqualification','Employee','>',10,'DisqualifyAll',
  N'New employee joining after the 10th of the (last) month of the period has no eligible month and earns no incentive (joined on/before the 10th counts that month).', NULL),
 ('LeftDuringMonth','Disqualification','Employee','=',1,'DisqualifyAll',
  N'Left the company during the month -> not eligible.', 'Monthly'),
 ('LeftDuringQuarter','Disqualification','Employee','=',1,'DisqualifyAll',
  N'Must complete the quarter and the observation month; left before the last day of the observation month -> not eligible.', 'Quarterly'),
 ('FollowUpVsPrevQtrAvgPct','ObservationMonth','Portfolio','>=',90,'GateContinue',
  N'Maintenance/observation month sales must be >= 90% of the preceding quarter average monthly sales (institutional sales excluded) or no quarterly incentive.', 'Quarterly');

DECLARE @ins TABLE (RuleId INT, PolicyVersionId INT, MetricCode VARCHAR(60));

INSERT INTO cfg.RuleDef
    (PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator,
     ThresholdNumeric, ThresholdText, Effect, SequenceNo, Description, ParamsJson)
OUTPUT inserted.RuleId, inserted.PolicyVersionId, inserted.MetricCode INTO @ins
SELECT pv.PolicyVersionId, NULL, s.RuleType, s.RuleScope, s.MetricCode, s.Operator,
       s.Threshold, NULL, s.Effect, 10, s.Descr, NULL
FROM cfg.PolicyVersion pv
JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
JOIN @std s ON (s.Freq IS NULL OR s.Freq = pol.Frequency)
WHERE pol.CompanyId = 1
  AND NOT EXISTS (SELECT 1 FROM cfg.RuleDef r
                  WHERE r.PolicyVersionId = pv.PolicyVersionId AND r.MetricCode = s.MetricCode);

INSERT INTO audit.ConfigHistory (EntityType, EntityId, Action, ChangedBy, ChangedAt, NewValueJson)
SELECT 'RuleDef', i.RuleId, 'Create', 'admin (seed cookbook disqualifications, script 24)', SYSUTCDATETIME(),
       CONCAT('{"PolicyVersionId":', i.PolicyVersionId, ',"MetricCode":"', i.MetricCode, '"}')
FROM @ins i;

DECLARE @n INT = (SELECT COUNT(*) FROM @ins);
PRINT CONCAT('24_seed_disqualification_rules.sql applied. Rules inserted: ', @n);

-- readback: disqualification rule coverage per policy version
SELECT pol.Code AS PolicyCode, pol.Frequency, pv.PolicyVersionId AS PvId,
       STRING_AGG(r.MetricCode, ', ') WITHIN GROUP (ORDER BY r.MetricCode) AS DisqRules
FROM cfg.PolicyVersion pv
JOIN cfg.Policy pol ON pol.PolicyId = pv.PolicyId
LEFT JOIN cfg.RuleDef r ON r.PolicyVersionId = pv.PolicyVersionId
     AND r.RuleType IN ('Disqualification','ObservationMonth')
WHERE pol.CompanyId = 1
GROUP BY pol.Code, pol.Frequency, pv.PolicyVersionId
ORDER BY pol.Code, pv.PolicyVersionId;
GO
