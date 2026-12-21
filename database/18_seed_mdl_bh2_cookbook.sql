/* ============================================================================
   18_seed_mdl_bh2_cookbook.sql
   BH-2 (Brave Heart 2) 2026 incentive policies, generated from
   "MDL Incentive Cookbook 2026 (All Teams).xlsx" (sheet BH2).
   Idempotent. Creates two Policy-Builder policies for BusinessUnit BH2:
     * MDL-BH2-2026-Q1-OB  (QuarterlyValue : FixedAmountValueSlab + QualitativeUCC)
     * MDL-BH2-2026-NP-NOB (AG2Monthly     : AchievementBandPerPack per new-product SKU)
   Structurally validated: 72 quarterly + 135 monthly slab values match the cookbook.
   ============================================================================ */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @BH2 INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='BH2');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');
DECLARE @fam_EMP INT=(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@BH2 AND Code='EMPATOR');
DECLARE @fam_ROS INT=(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@BH2 AND Code='ROSWIN');
IF @BH2 IS NULL RAISERROR('BH2 business unit not found',16,1);

/* ---- idempotent cleanup of prior runs of these two policies ---- */
DECLARE @delPV TABLE(PolicyVersionId INT, PolicyId INT);
INSERT INTO @delPV(PolicyVersionId,PolicyId) SELECT pv.PolicyVersionId, p.PolicyId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-BH2-2026-Q1-OB','MDL-BH2-2026-NP-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT PolicyVersionId FROM @delPV);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT PolicyVersionId FROM @delPV);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT PolicyVersionId FROM @delPV);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT PolicyVersionId FROM @delPV);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT PolicyVersionId FROM @delPV);
DELETE FROM cfg.Period WHERE CompanyId=@MDL AND Code='Q1-2026-BH2';
DELETE FROM cfg.Policy WHERE Code IN ('MDL-BH2-2026-Q1-OB','MDL-BH2-2026-NP-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code LIKE 'BH2NP%';

/* ================= QUARTERLY : MDL-BH2-2026-Q1-OB ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BH2,'MDL-BH2-2026-Q1-OB',N'MDL-BH2-2026-Q1-OB',N'QuarterlyValue',N'Quarterly',1);
DECLARE @PolQ INT=SCOPE_IDENTITY();
INSERT INTO cfg.Period(CompanyId,PeriodType,Code,Name,StartDate,EndDate,FollowUpMonthStart,FollowUpMonthEnd) VALUES(@MDL,'Quarter','Q1-2026-BH2',N'Q1 2026 BH-2','2026-01-01','2026-03-31','2026-04-01','2026-04-30');
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@PolQ,1,'2026-01-01','2026-03-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'BH-2 Q1 2026 quarterly: per-brand 3/2/1 focus-brand value tables (QUANT) + UCC GOLQ (QUAL); OB per brand >=90% (cut-off 89.5); portfolio gate >=95% (cut-off 94.5). Generated from MDL Incentive Cookbook 2026.');
DECLARE @PVQ INT=SCOPE_IDENTITY();

INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PVQ,'QUANT_TM',N'Quantitative - TM','FixedAmountValueSlab',@RG_TM,1,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
(@PVQ,'QUANT_FM',N'Quantitative - FM','FixedAmountValueSlab',@RG_FM,2,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
(@PVQ,'QUANT_SM',N'Quantitative - SM_HOS','FixedAmountValueSlab',@RG_SM,3,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
(@PVQ,'QUAL_TM',N'Qualitative UCC - TM','QualitativeUCC',@RG_TM,4,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}'),
(@PVQ,'QUAL_FM',N'Qualitative UCC - FM','QualitativeUCC',@RG_FM,4,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}'),
(@PVQ,'QUAL_SM',N'Qualitative UCC - SM_HOS','QualitativeUCC',@RG_SM,4,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}');

INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PVQ,c.ComponentId,'SS_'+c.Code,c.Name,'FixedAmountByAchievementBand','LookupFixedAmount','PortfolioAchievementPct','Amount' FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PVQ;

INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PVQ,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',94.5,'GateContinue',1,N'Total portfolio value achievement (rounds to 95%) gates both quant & qual.'),
(@PVQ,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,50000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,75000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,100000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,150000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,25000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,50000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,75000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,22500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,30000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,45000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,25000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,35000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,50000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,7500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,12500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,17500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,25000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,4500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,7500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,10500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,15000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,40000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,100000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,125000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,150000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,20000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,50000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,62500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,75000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,12000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,30000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,37500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,45000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,10000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,50000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,75000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,100000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,5000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,25000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,37500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,50000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,3000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,15000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,22500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,30000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,30000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,125000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,150000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,175000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,62500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,75000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,87500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,9000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,45000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,52500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,5000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,75000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,100000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,1,125000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,2500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,50000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,1,62500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,1500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,22500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,30000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,1,37500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVQ AND c.Code='QUAL_SM';

/* ================= MONTHLY : MDL-BH2-2026-NP-NOB (per-pack new products) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BH2,'MDL-BH2-2026-NP-NOB',N'MDL-BH2-2026-NP-NOB',N'AG2Monthly',N'Monthly',1);
DECLARE @PolM INT=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@PolM,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'BH-2 2026 monthly new-product per-pack: per-pack PKR rate by SKU unit-achievement band and designation (TM/FM/SM_HOS); gate >=90% per SKU (cut-off 89.5); no observation. Generated from MDL Incentive Cookbook 2026. NOTE: achievement measured on UNITS per cookbook.');
DECLARE @PVM INT=SCOPE_IDENTITY();

INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BH2,@fam_EMP,'BH2NP01',N'Empator-L 10+5mg',0,1),
(@BH2,@fam_EMP,'BH2NP02',N'Empator-L 25+5mg',0,1),
(@BH2,@fam_ROS,'BH2NP03',N'Roswin EZ 10+10mg',0,1),
(@BH2,@fam_ROS,'BH2NP04',N'Roswin EZ 20+10mg',0,1),
(@BH2,@fam_ROS,'BH2NP05',N'Roswin EZ 5+10mg',0,1),
(@BH2,@fam_EMP,'BH2NP06',N'Empator-LM XR 5+2.5+1000mg',0,1),
(@BH2,@fam_EMP,'BH2NP07',N'Empator-LM XR 12.5+2.5+1000mg',0,1),
(@BH2,@fam_EMP,'BH2NP08',N'Empator-LM XR 10+5+1000mg',0,1),
(@BH2,@fam_EMP,'BH2NP09',N'Empator-LM XR 25+5+1000mg',0,1);

INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,SequenceNo,ParamsJson) VALUES
(@PVM,'PP_BH2NP01',N'Empator-L 10+5mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP01'),1,NULL),
(@PVM,'PP_BH2NP02',N'Empator-L 25+5mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP02'),2,NULL),
(@PVM,'PP_BH2NP03',N'Roswin EZ 10+10mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP03'),3,NULL),
(@PVM,'PP_BH2NP04',N'Roswin EZ 20+10mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP04'),4,NULL),
(@PVM,'PP_BH2NP05',N'Roswin EZ 5+10mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP05'),5,NULL),
(@PVM,'PP_BH2NP06',N'Empator-LM XR 5+2.5+1000mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP06'),6,NULL),
(@PVM,'PP_BH2NP07',N'Empator-LM XR 12.5+2.5+1000mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP07'),7,NULL),
(@PVM,'PP_BH2NP08',N'Empator-LM XR 10+5+1000mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP08'),8,NULL),
(@PVM,'PP_BH2NP09',N'Empator-LM XR 25+5+1000mg per-pack by band','AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH2 AND Code='BH2NP09'),9,NULL);

INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PVM,c.ComponentId,'SS_'+c.Code,c.Name,'PerPackByAchievementBand','PerPackByBandRate','PortfolioAchievementPct','PerPackRate' FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PVM;

INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PVM,NULL,'Eligibility','Brand','BrandValueAchPct','>=',89.5,'GateContinue',1,N'Per-SKU achievement must reach 90% (cut-off 89.5); below the first band pays zero.');

INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,8.56,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,12.84,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,21.4,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,34.24,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,42.8,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,4.28,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,6.42,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,10.7,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,17.12,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,21.4,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,2.14,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,3.21,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,5.35,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,8.56,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,10.7,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,12.38,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,18.57,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,30.95,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,49.52,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,61.9,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,6.19,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,9.29,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,15.48,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,24.76,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,30.95,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,3.1,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,4.64,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,7.74,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,12.38,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,15.48,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,7.65,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,11.48,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,19.13,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,30.6,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,38.25,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,3.83,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,5.74,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,9.56,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,15.3,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,19.13,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.91,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,2.87,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,4.78,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,7.65,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,9.56,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,11.56,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,17.34,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,28.9,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,46.24,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,57.8,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,5.78,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,8.67,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,14.45,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,23.12,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,28.9,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,2.89,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,4.34,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,7.23,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,11.56,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,14.45,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,4.93,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,7.4,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,12.33,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,19.72,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,24.65,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2.47,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,3.7,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,6.16,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,9.86,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,12.33,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.23,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1.85,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,3.08,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,4.93,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,6.16,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,4.76,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,7.14,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,11.9,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,19.04,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,23.8,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2.38,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,3.57,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,5.95,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,9.52,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,11.9,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.19,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1.79,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,2.98,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,4.76,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,5.95,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,5.47,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,8.21,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,13.69,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,21.9,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,27.37,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2.74,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,4.11,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,6.84,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,10.95,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,13.69,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.37,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,2.05,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,3.42,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,5.47,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,6.84,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,5.95,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,8.93,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,14.88,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,23.8,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,29.75,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2.98,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,4.46,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,7.44,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,11.9,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,14.88,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.49,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,2.23,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,3.72,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,5.95,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,7.44,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,6.43,N'TM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,9.64,N'TM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,100.4999,0,16.07,N'TM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'TM',4,100.5,105.4999,0,25.7,N'TM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'TM',5,105.5,NULL,1,32.13,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,3.21,N'FM 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,4.82,N'FM 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,100.4999,0,8.03,N'FM 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'FM',4,100.5,105.4999,0,12.85,N'FM 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'FM',5,105.5,NULL,1,16.07,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1.61,N'SM_HOS 90%-95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,2.41,N'SM_HOS 96%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,100.4999,0,4.02,N'SM_HOS 100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,100.5,105.4999,0,6.43,N'SM_HOS 101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,105.5,NULL,1,8.03,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PVM AND c.Code='PP_BH2NP09';

COMMIT;
PRINT 'BH2 policies generated: quarterly slabs=, monthly slabs=';
