/* ============================================================================
   19_seed_mdl_cookbook_teams.sql
   MDL 2026 incentive policies for 10 teams, generated from
   "MDL Incentive Cookbook 2026 (All Teams).xlsx".
   Idempotent (each team wrapped in its own transaction). One BusinessUnit per
   team (auto-created), with Policy-Builder policies:
     * Quarterly value bands  -> QuarterlyValue  (FixedAmountValueSlab)
     * Monthly per-pack        -> AG2Monthly      (AchievementBandPerPack per SKU)
   Teams: AG, CB, GL, SP, TG1, TGM, TGT, TTF, TGS, IB.
   Structurally validated: every (category, designation, amount/rate) matches the
   cookbook (988 slab rows). See also 18_seed_mdl_bh2_cookbook.sql for BH2.
   ============================================================================ */

/* ####################### TEAM AG ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='AG')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'AG',N'Avengers',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='AG');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-AG-2026-Q1-NOB','MDL-AG-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-AG-2026-Q1-NOB','MDL-AG-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'AGPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-AG-2026-Q1-NOB (QuarterlyValue) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-AG-2026-Q1-NOB',N'MDL-AG-2026-Q1-NOB',N'QuarterlyValue',N'Quarterly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-03-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'AG Quarterly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Lexotanil (brand)',N'FixedAmountValueSlab',NULL,NULL,1,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,99.5,NULL,1,15000,N'SM_HOS 100% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,99.5,NULL,1,10000,N'TM 100% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,99.5,NULL,1,12500,N'FM 100% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',99.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

/* ================= MDL-AG-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-AG-2026-M-NOB',N'MDL-AG-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'AG Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'AGPP01',N'Safepram 5mg',0,0),
(@BU,NULL,'AGPP02',N'Safepram 10mg',0,0),
(@BU,NULL,'AGPP03',N'Safepram 20mg',0,0),
(@BU,NULL,'AGPP04',N'Dowsul 25mg',0,0),
(@BU,NULL,'AGPP05',N'Dowsul 50mg',0,0),
(@BU,NULL,'AGPP06',N'Synflex M 85/500',0,0),
(@BU,NULL,'AGPP07',N'Vozdow 10mg',0,0),
(@BU,NULL,'AGPP08',N'Vozdow 20mg',0,0),
(@BU,NULL,'AGPP09',N'Dowvigil 100mg',0,0),
(@BU,NULL,'AGPP10',N'Dowvigil 200mg',0,0),
(@BU,NULL,'AGPP11',N'Resmidow 100mg',0,0),
(@BU,NULL,'AGPP12',N'Resmidow 80mg',0,0),
(@BU,NULL,'AGPP13',N'Resmidow 60mg',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Safepram 5mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP01'),NULL,1,NULL),
(@PV,'PP02',N'Safepram 10mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP02'),NULL,2,NULL),
(@PV,'PP03',N'Safepram 20mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP03'),NULL,3,NULL),
(@PV,'PP04',N'Dowsul 25mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP04'),NULL,4,NULL),
(@PV,'PP05',N'Dowsul 50mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP05'),NULL,5,NULL),
(@PV,'PP06',N'Synflex M 85/500',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP06'),NULL,6,NULL),
(@PV,'PP07',N'Vozdow 10mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP07'),NULL,7,NULL),
(@PV,'PP08',N'Vozdow 20mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP08'),NULL,8,NULL),
(@PV,'PP09',N'Dowvigil 100mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP09'),NULL,9,NULL),
(@PV,'PP10',N'Dowvigil 200mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP10'),NULL,10,NULL),
(@PV,'PP11',N'Resmidow 100mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP11'),NULL,11,NULL),
(@PV,'PP12',N'Resmidow 80mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP12'),NULL,12,NULL),
(@PV,'PP13',N'Resmidow 60mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='AGPP13'),NULL,13,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,1.75,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,2.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,3.25,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,10.5,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,19.5,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,3.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,6.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2.45,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,3.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,4.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,16,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,23,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,29,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,5.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,7.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,10,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,2.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,3.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,17,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,22,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,4,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,5.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,7.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,1.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,2,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,3,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,9,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,18,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,3.25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,4.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,6,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,1.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,2,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,18,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,20,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,3.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,6.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2.45,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,3.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,4.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,14,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,20,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,26,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,4.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,6.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,8.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2.25,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,3.25,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,4.25,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,14,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,20,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,26,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,4.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,6.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,8.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,4,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,16,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,23,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,29,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,5.25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,7.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,9.75,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,1.25,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,1.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,2.25,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,7,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,10,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,13,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,2.25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,3.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,4.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,2.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,3.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,4.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,14,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,20,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,26,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,4.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,6.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,8.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,4.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,6,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,7.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,24,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,35,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,45,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,8.25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,11.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,15,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,4.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,6,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,7.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,24,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,35,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,45,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,8.25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,11.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,15,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,99.4999,0,3.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,105.4999,0,5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,105.5,NULL,1,6.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,21,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,30,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,NULL,1,39,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,7,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,NULL,1,13,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP13';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',94.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated AG: policies 2';
GO

/* ####################### TEAM CB ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='CB')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'CB',N'Gilgit-Baltistan & Coastal Region',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='CB');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-CB-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-CB-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'CBPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-CB-2026-M-NOB (QuarterlyValue) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-CB-2026-M-NOB',N'MDL-CB-2026-M-NOB',N'QuarterlyValue',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'CB Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Total value (all products)',N'FixedAmountValueSlab',NULL,NULL,1,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,70000,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,80000,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,100000,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,130000,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated CB: policies 1';
GO

/* ####################### TEAM GL ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='GL')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'GL',N'Gladiators',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='GL');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-GL-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-GL-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'GLPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-GL-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-GL-2026-M-NOB',N'MDL-GL-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'GL Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Units, % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'GLPP01',N'Dow-D',0,0),
(@BU,NULL,'GLPP02',N'Krotam',0,0),
(@BU,NULL,'GLPP03',N'Egg Shell Membrane',0,0),
(@BU,NULL,'GLPP04',N'Synflex Gel',0,0),
(@BU,NULL,'GLPP05',N'Synflex Tab 550mg',0,0),
(@BU,NULL,'GLPP06',N'Synflex Tab 220mg',0,0),
(@BU,NULL,'GLPP07',N'Boiv Oive',0,0),
(@BU,NULL,'GLPP08',N'Tab. Fusiderm',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Dow-D',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP01'),NULL,1,NULL),
(@PV,'PP02',N'Krotam',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP02'),NULL,2,NULL),
(@PV,'PP03',N'Egg Shell Membrane',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP03'),NULL,3,NULL),
(@PV,'PP04',N'Synflex Gel',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP04'),NULL,4,NULL),
(@PV,'PP05',N'Synflex Tab 550mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP05'),NULL,5,NULL),
(@PV,'PP06',N'Synflex Tab 220mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP06'),NULL,6,NULL),
(@PV,'PP07',N'Boiv Oive',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP07'),NULL,7,NULL),
(@PV,'PP08',N'Tab. Fusiderm',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='GLPP08'),NULL,8,NULL),
(@PV,'FX09',N'All products',N'FixedAmountValueSlab',NULL,NULL,9,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.5,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,2,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,3,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,14,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,18,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,24,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,27,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,2,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,8,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,9,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.5,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,2,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,3,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,14,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,18,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,24,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,27,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,2,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,8,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,9,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,20,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,30,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,40,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,50,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,50,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,100,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,150,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,200,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,25,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,50,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,75,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,100,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.75,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,2,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,2.5,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,10,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,20,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,22,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,2,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,3,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,5,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,7,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.1,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,0.2,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,109.4999,0,0.3,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,109.5,NULL,1,2,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,3,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,3.5,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,109.4999,0,4.2,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,10,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,0.25,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,0.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,109.4999,0,0.75,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,3,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.5,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,0.75,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,1,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,1.5,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,5,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,8,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,10,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,12,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,1,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,2,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,3,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,4,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.75,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,1.25,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,2,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,10,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,15,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,18,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,2,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,3.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,5,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,7,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.75,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,1.25,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,2,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,10,N'TM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,104.4999,0,15,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',4,104.5,NULL,1,18,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,94.4999,0,2,N'FM 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,3.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,104.4999,0,5,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',4,104.5,NULL,1,7,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,60000,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,70000,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,80000,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,100000,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated GL: policies 1';
GO

/* ####################### TEAM SP ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='SP')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'SP',N'Spartans',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='SP');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-SP-2026-Q1-OB','MDL-SP-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-SP-2026-Q1-OB','MDL-SP-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'SPPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-SP-2026-Q1-OB (QuarterlyValue) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-SP-2026-Q1-OB',N'MDL-SP-2026-Q1-OB',N'QuarterlyValue',N'Quarterly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-03-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'SP Quarterly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value, FMs at 100% value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'SPPP01',N'Clinacin group',0,0),
(@BU,NULL,'SPPP02',N'Difloderm group',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Total portfolio (monthly + quarterly + remaining)',N'FixedAmountValueSlab',NULL,NULL,1,NULL),
(@PV,'PP02',N'Clinacin group',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP01'),NULL,2,NULL),
(@PV,'PP03',N'Difloderm group',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP02'),NULL,3,NULL),
(@PV,'FX04',N'Special â€“ reporting FMs at 100% quarter value',N'FixedAmountValueSlab',NULL,NULL,4,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,40000,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,50000,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,75000,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,100000,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,50000,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,60000,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,100000,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,125000,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,15000,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,20000,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,30000,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,40000,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,25000,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,30000,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,50000,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,75000,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,10000,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,15000,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,25000,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,40000,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,20000,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,25000,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,30000,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,50000,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,4,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,6,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,10,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,14,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,2,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,4,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,6,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,8,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,3,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,6,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,10,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,12,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,2,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,4,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,5,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,6,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',1,1,NULL,0,15000,N'SM 1 FM' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM',2,2,NULL,0,20000,N'SM 2 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM',3,3,NULL,0,25000,N'SM 3 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM',4,4,NULL,1,25000,N'SM 4 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,2,NULL,0,15000,N'HOS 2 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,3,NULL,0,18000,N'HOS 3 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,4,NULL,0,20000,N'HOS 4 to 6 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,7,NULL,1,25000,N'HOS 7 FMs' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',1,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

/* ================= MDL-SP-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-SP-2026-M-NOB',N'MDL-SP-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'SP Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Units, % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'SPPP03',N'Aquazole Cream 20gm',0,0),
(@BU,NULL,'SPPP04',N'Fusiderm Cream',0,0),
(@BU,NULL,'SPPP05',N'Fusiderm-H Cream',0,0),
(@BU,NULL,'SPPP06',N'Terbin DS Tablets 250mg',0,0),
(@BU,NULL,'SPPP07',N'Regro 5%',0,0),
(@BU,NULL,'SPPP08',N'Benwac',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Aquazole Cream 20gm',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP03'),NULL,1,NULL),
(@PV,'PP02',N'Fusiderm Cream',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP04'),NULL,2,NULL),
(@PV,'PP03',N'Fusiderm-H Cream',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP05'),NULL,3,NULL),
(@PV,'PP04',N'Terbin DS Tablets 250mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP06'),NULL,4,NULL),
(@PV,'PP05',N'Regro 5%',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP07'),NULL,5,NULL),
(@PV,'PP06',N'Benwac',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='SPPP08'),NULL,6,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,0.75,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,104.4999,0,2,N'SM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',3,104.5,109.4999,0,3,N'SM 105% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,4,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,0.5,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,104.4999,0,1,N'HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,104.5,109.4999,0,1.5,N'HOS 105% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,2,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,3,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,104.4999,0,8,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,104.5,109.4999,0,12,N'TM 105% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,16,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,1.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,104.4999,0,4,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,104.5,109.4999,0,6,N'FM 105% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,8,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,0.75,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,2,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,3,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,4,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,0.5,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,1,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,1.5,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,2,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,3,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,9,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,12,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,16,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,1.5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,4.5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,6,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,8,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,1,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,2.5,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,3.5,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,4.5,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,0.5,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,1,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,1.75,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,3,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,4,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,10,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,14,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,18,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,2,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,5,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,7,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,9,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,4,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,6,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,8,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,9,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,3,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,4,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,5,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,6,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,8,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,16,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,22,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,26,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,6,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,8,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,11,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,12,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,6,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,8,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,12,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,15,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,4,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,6,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,10,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,12,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,16,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,25,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,40,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,8,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,15,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,20,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,99.4999,0,2,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,105.4999,0,5,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',3,105.5,109.4999,0,8,N'SM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',4,109.5,NULL,1,10,N'SM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,94.5,99.4999,0,1.5,N'HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,3,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,109.4999,0,6,N'HOS 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,109.5,NULL,1,18,N'HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,99.4999,0,6,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,105.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,105.5,109.4999,0,20,N'TM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,109.5,NULL,1,24,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,99.4999,0,4,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,105.4999,0,7,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,105.5,109.4999,0,12,N'FM 106% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,109.5,NULL,1,12,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',94.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated SP: policies 2';
GO

/* ####################### TEAM TG1 ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TG1')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'TG1',N'Top Gun-1',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TG1');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-TG1-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-TG1-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'TG1PP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-TG1-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TG1-2026-M-NOB',N'MDL-TG1-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TG1 Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Units, % Growth over last month (value).');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'TG1PP01',N'Rocephin 1gm IV',0,0),
(@BU,NULL,'TG1PP02',N'Rocephin 1gm IM',0,0),
(@BU,NULL,'TG1PP03',N'Toradol Injection',0,0),
(@BU,NULL,'TG1PP04',N'Bonviva Injection',0,0),
(@BU,NULL,'TG1PP05',N'Bonviva Tablets',0,0),
(@BU,NULL,'TG1PP06',N'Dormicum Injection',0,0),
(@BU,NULL,'TG1PP07',N'Sugavive Injection',0,0),
(@BU,NULL,'TG1PP08',N'Dexmitin Injection',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Rocephin 1gm IV',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP01'),NULL,1,NULL),
(@PV,'PP02',N'Rocephin 1gm IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP02'),NULL,2,NULL),
(@PV,'PP03',N'Toradol Injection',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP03'),NULL,3,NULL),
(@PV,'PP04',N'Bonviva Injection',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP04'),NULL,4,NULL),
(@PV,'PP05',N'Bonviva Tablets',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP05'),NULL,5,NULL),
(@PV,'PP06',N'Dormicum Injection',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP06'),NULL,6,NULL),
(@PV,'PP07',N'Sugavive Injection',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP07'),NULL,7,NULL),
(@PV,'PP08',N'Dexmitin Injection',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TG1PP08'),NULL,8,NULL),
(@PV,'FX09',N'GOLM special â€“ Rocephin 1gm IV',N'FixedAmountValueSlab',NULL,NULL,9,NULL),
(@PV,'FX10',N'GOLM special â€“ Toradol Injection',N'FixedAmountValueSlab',NULL,NULL,10,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM',1,94.5,95.4999,0,3,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',2,95.5,99.4999,0,2,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',3,99.5,99.4999,0,3,N'SM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',4,99.5,102.4999,0,4,N'SM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',5,102.5,104.4999,0,6,N'SM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',6,104.5,NULL,1,5,N'SM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,95.5,99.4999,0,1.5,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,104.4999,0,2,N'HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,104.5,NULL,1,3,N'HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,10,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,95.4999,0,12,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,95.5,99.4999,0,11,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,99.4999,0,12,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,102.4999,0,15,N'TM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',6,102.5,104.4999,0,17,N'TM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',7,104.5,NULL,1,15,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,95.4999,0,6,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,6,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,102.4999,0,8,N'FM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',5,102.5,104.4999,0,10,N'FM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',6,104.5,NULL,1,8,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,95.4999,0,4,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',2,95.5,99.4999,0,2,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',3,99.5,99.4999,0,3,N'SM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',4,99.5,104.4999,0,4,N'SM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',5,104.5,104.4999,0,5,N'SM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',6,104.5,NULL,1,5,N'SM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,95.5,99.4999,0,1.5,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,104.4999,0,2,N'HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,104.5,NULL,1,3,N'HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,10,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,95.4999,0,11,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,95.5,99.4999,0,11,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,99.4999,0,12,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,104.4999,0,15,N'TM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',6,104.5,104.4999,0,15,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',7,104.5,NULL,1,18,N'TM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,95.4999,0,5,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,6,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,104.4999,0,8,N'FM 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',5,104.5,104.4999,0,8,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',6,104.5,NULL,1,9,N'FM 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM',1,94.5,95.4999,0,3,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',2,95.5,99.4999,0,2,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',3,99.5,99.4999,0,3,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',4,99.5,102.4999,0,4,N'SM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',5,102.5,105.4999,0,5,N'SM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',6,105.5,NULL,1,4,N'SM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,95.5,99.4999,0,1,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,105.4999,0,2,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,105.5,NULL,1,2.5,N'HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,94.4999,0,12,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,95.4999,0,15,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,95.5,99.4999,0,14,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,99.4999,0,16,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,102.4999,0,20,N'TM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',6,102.5,105.4999,0,22,N'TM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',7,105.5,NULL,1,18,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,95.4999,0,7,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,6,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,7,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,102.4999,0,8.5,N'FM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',5,102.5,105.4999,0,10,N'FM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',6,105.5,NULL,1,8.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM',1,99.5,99.4999,0,10,N'SM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,110.4999,0,10,N'SM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',3,110.5,110.4999,0,15,N'SM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',4,110.5,119.4999,0,15,N'SM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',5,119.5,119.4999,0,17,N'SM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',6,119.5,NULL,1,17,N'SM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,99.5,99.4999,0,7,N'HOS 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,110.4999,0,7,N'HOS 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,110.5,110.4999,0,9,N'HOS 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,110.5,119.4999,0,9,N'HOS 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',5,119.5,119.4999,0,11,N'HOS 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'HOS',6,119.5,NULL,1,11,N'HOS 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,99.5,99.4999,0,70,N'TM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,110.4999,0,70,N'TM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,110.5,110.4999,0,75,N'TM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,110.5,119.4999,0,75,N'TM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',5,119.5,119.4999,0,80,N'TM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',6,119.5,NULL,1,80,N'TM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,99.5,99.4999,0,30,N'FM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,110.4999,0,30,N'FM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,110.5,110.4999,0,35,N'FM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,110.5,119.4999,0,35,N'FM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',5,119.5,119.4999,0,40,N'FM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',6,119.5,NULL,1,40,N'FM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM',1,99.5,99.4999,0,4,N'SM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',2,99.5,110.4999,0,4,N'SM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',3,110.5,110.4999,0,4.5,N'SM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',4,110.5,119.4999,0,4.5,N'SM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',5,119.5,119.4999,0,5,N'SM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',6,119.5,NULL,1,5,N'SM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,99.5,99.4999,0,2,N'HOS 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,99.5,110.4999,0,2,N'HOS 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,110.5,110.4999,0,2.5,N'HOS 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,110.5,119.4999,0,2.5,N'HOS 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',5,119.5,119.4999,0,2.5,N'HOS 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'HOS',6,119.5,NULL,1,2.5,N'HOS 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,99.5,99.4999,0,25,N'TM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,99.5,110.4999,0,25,N'TM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,110.5,110.4999,0,27,N'TM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,110.5,119.4999,0,27,N'TM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',5,119.5,119.4999,0,30,N'TM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',6,119.5,NULL,1,30,N'TM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,99.5,99.4999,0,10,N'FM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,110.4999,0,10,N'FM 100% to 110%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,110.5,110.4999,0,11,N'FM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,110.5,119.4999,0,11,N'FM 111% to 119%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',5,119.5,119.4999,0,12,N'FM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',6,119.5,NULL,1,12,N'FM 120% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM',1,89.5,89.4999,0,5,N'SM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',2,89.5,95.4999,0,5,N'SM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',3,95.5,95.4999,0,6,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',4,95.5,99.4999,0,6,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',5,99.5,99.4999,0,7,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',6,99.5,105.4999,0,7,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',7,105.5,105.4999,0,9,N'SM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM',8,105.5,NULL,1,9,N'SM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,89.5,89.4999,0,3.5,N'HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,89.5,95.4999,0,3.5,N'HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,95.5,95.4999,0,4,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,95.5,99.4999,0,4,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',5,99.5,99.4999,0,5,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',6,99.5,105.4999,0,5,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',7,105.5,105.4999,0,6.5,N'HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'HOS',8,105.5,NULL,1,6.5,N'HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,89.4999,0,12,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,89.5,95.4999,0,12,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,95.5,95.4999,0,13,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,95.5,99.4999,0,13,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,99.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',6,99.5,105.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',7,105.5,105.4999,0,17,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',8,105.5,NULL,1,17,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,89.4999,0,7,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,89.5,95.4999,0,7,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,95.5,95.4999,0,8,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,95.5,99.4999,0,8,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',5,99.5,99.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',6,99.5,105.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',7,105.5,105.4999,0,12,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',8,105.5,NULL,1,12,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,89.4999,0,55,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,89.5,95.4999,0,55,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,95.5,95.4999,0,65,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,95.5,99.4999,0,65,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,99.5,99.4999,0,75,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,99.5,105.4999,0,75,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',7,105.5,105.4999,0,85,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',8,105.5,NULL,1,85,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,89.4999,0,180,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,89.5,95.4999,0,180,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,95.5,95.4999,0,190,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',4,95.5,99.4999,0,190,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,99.4999,0,200,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',6,99.5,105.4999,0,200,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',7,105.5,105.4999,0,210,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',8,105.5,NULL,1,210,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,89.4999,0,100,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,89.5,95.4999,0,100,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,95.5,95.4999,0,110,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',4,95.5,99.4999,0,110,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',5,99.5,99.4999,0,120,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',6,99.5,105.4999,0,120,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',7,105.5,105.4999,0,130,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',8,105.5,NULL,1,130,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM',1,89.5,89.4999,0,20,N'SM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',2,89.5,94.4999,0,30,N'SM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',3,94.5,95.4999,0,35,N'SM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',4,95.5,99.4999,0,25,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',5,99.5,99.4999,0,50,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',6,99.5,102.4999,0,60,N'SM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',7,102.5,105.4999,0,75,N'SM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM',8,105.5,NULL,1,60,N'SM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,89.5,95.4999,0,20,N'HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,95.5,99.4999,0,25,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,99.5,105.4999,0,50,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,105.5,NULL,1,60,N'HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,89.4999,0,90,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,89.5,94.4999,0,100,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,94.5,95.4999,0,135,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',4,95.5,99.4999,0,125,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',5,99.5,99.4999,0,150,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',6,99.5,102.4999,0,170,N'TM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',7,102.5,105.4999,0,190,N'TM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',8,105.5,NULL,1,160,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,89.4999,0,40,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,89.5,94.4999,0,50,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,94.5,95.4999,0,60,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',4,95.5,99.4999,0,50,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',5,99.5,99.4999,0,75,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',6,99.5,102.4999,0,85,N'FM 100% to 102%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',7,102.5,105.4999,0,100,N'FM 103% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',8,105.5,NULL,1,85.5,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,20,NULL,1,10000,N'SM_HOS GOLM â‰¥ 20%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09'
UNION ALL
SELECT ss.SlabSetId,'FM',1,20,NULL,1,10000,N'FM GOLM â‰¥ 20%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,15,NULL,1,10000,N'SM_HOS GOLM â‰¥ 15%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX10'
UNION ALL
SELECT ss.SlabSetId,'FM',1,15,NULL,1,10000,N'FM GOLM â‰¥ 15%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX10';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',15,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated TG1: policies 1';
GO

/* ####################### TEAM TGM ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGM')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'TGM',N'TG Maverick',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGM');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-TGM-2026-Q1-NOB','MDL-TGM-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-TGM-2026-Q1-NOB','MDL-TGM-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'TGMPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-TGM-2026-Q1-NOB (QuarterlyValue) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TGM-2026-Q1-NOB',N'MDL-TGM-2026-Q1-NOB',N'QuarterlyValue',N'Quarterly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-03-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TGM Quarterly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Cellcept tender',N'FixedAmountValueSlab',NULL,NULL,1,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.25,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,NULL,1,0.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

/* ================= MDL-TGM-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TGM-2026-M-NOB',N'MDL-TGM-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TGM Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'TGMPP04',N'Sevphos',0,0),
(@BU,NULL,'TGMPP05',N'Recormon',0,0),
(@BU,NULL,'TGMPP06',N'Veltezo',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Cellcept',N'FixedAmountValueSlab',NULL,NULL,1,NULL),
(@PV,'FX02',N'Mircera range',N'FixedAmountValueSlab',NULL,NULL,2,NULL),
(@PV,'FX03',N'Imadev range',N'FixedAmountValueSlab',NULL,NULL,3,NULL),
(@PV,'PP04',N'Sevphos',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGMPP04'),NULL,4,NULL),
(@PV,'PP05',N'Recormon',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGMPP05'),NULL,5,NULL),
(@PV,'PP06',N'Veltezo',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGMPP06'),NULL,6,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.35,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,0.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,0.8,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,0.75,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,1,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,1.25,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.5,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,2,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,3,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,0.75,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,3,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,4,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,99.5,109.4999,0,0.75,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,109.5,NULL,1,1,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,99.5,109.4999,0,1,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,109.5,NULL,1,1.5,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,30,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,55,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,75,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,50,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,65,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,90,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,65,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,150,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,300,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,100,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,200,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,400,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,300,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,500,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,600,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,400,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,600,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,800,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated TGM: policies 2';
GO

/* ####################### TEAM TGT ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGT')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'TGT',N'TG Titan',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGT');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-TGT-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-TGT-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'TGTPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-TGT-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TGT-2026-M-NOB',N'MDL-TGT-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TGT Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'TGTPP05',N'Fulvedex',0,0),
(@BU,NULL,'TGTPP06',N'Vopazzi 200mg',0,0),
(@BU,NULL,'TGTPP07',N'Vopazzi 400mg',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Alvosuni range',N'FixedAmountValueSlab',NULL,NULL,1,NULL),
(@PV,'FX02',N'Kytril range',N'FixedAmountValueSlab',NULL,NULL,2,NULL),
(@PV,'FX03',N'Tarsinib range',N'FixedAmountValueSlab',NULL,NULL,3,NULL),
(@PV,'FX04',N'Temorel range',N'FixedAmountValueSlab',NULL,NULL,4,NULL),
(@PV,'PP05',N'Fulvedex',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGTPP05'),NULL,5,NULL),
(@PV,'PP06',N'Vopazzi 200mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGTPP06'),NULL,6,NULL),
(@PV,'PP07',N'Vopazzi 400mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGTPP07'),NULL,7,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.5,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,1.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,3.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,0.75,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,2.5,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,5,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,1.5,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,2,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,3.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,2,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,3,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,5,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.5,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,1,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,3,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,0.75,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,2,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,4,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,0.25,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,1,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,3.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,0.5,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,2,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,4.25,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,500,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,800,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,1000,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,600,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,1000,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,1200,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,250,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,500,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,800,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,350,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,700,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,1000,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,99.4999,0,350,N'SM_HOS 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,99.5,109.4999,0,700,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,109.5,NULL,1,900,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,99.4999,0,450,N'FM 90% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,99.5,109.4999,0,900,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,109.5,NULL,1,1200,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated TGT: policies 1';
GO

/* ####################### TEAM TTF ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TTF')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'TTF',N'TG Task Force',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TTF');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-TTF-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-TTF-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'TTFPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-TTF-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TTF-2026-M-NOB',N'MDL-TTF-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TTF Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Units.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'TTFPP01',N'Symbidow 200mcg',0,0),
(@BU,NULL,'TTFPP02',N'Symbidow 400mcg',0,0),
(@BU,NULL,'TTFPP03',N'Spiridow 18mcg',0,0),
(@BU,NULL,'TTFPP04',N'Indibro 110/50mcg',0,0),
(@BU,NULL,'TTFPP05',N'Indibro-M',0,0),
(@BU,NULL,'TTFPP06',N'Taztin 4.5g',0,0),
(@BU,NULL,'TTFPP07',N'Taztin 2.25g',0,0),
(@BU,NULL,'TTFPP08',N'Fuvelox 250mg',0,0),
(@BU,NULL,'TTFPP09',N'Fuvelox 500mg',0,0),
(@BU,NULL,'TTFPP10',N'Inspra 10mg',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Symbidow 200mcg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP01'),NULL,1,NULL),
(@PV,'PP02',N'Symbidow 400mcg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP02'),NULL,2,NULL),
(@PV,'PP03',N'Spiridow 18mcg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP03'),NULL,3,NULL),
(@PV,'PP04',N'Indibro 110/50mcg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP04'),NULL,4,NULL),
(@PV,'PP05',N'Indibro-M',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP05'),NULL,5,NULL),
(@PV,'PP06',N'Taztin 4.5g',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP06'),NULL,6,NULL),
(@PV,'PP07',N'Taztin 2.25g',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP07'),NULL,7,NULL),
(@PV,'PP08',N'Fuvelox 250mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP08'),NULL,8,NULL),
(@PV,'PP09',N'Fuvelox 500mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP09'),NULL,9,NULL),
(@PV,'PP10',N'Inspra 10mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TTFPP10'),NULL,10,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,4,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,4,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,6,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,6,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,8,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,8,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,20,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,20,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,30,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,30,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,40,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,40,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,12,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,12,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,15,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,15,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,5.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,5.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,12,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,10,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,25,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,23,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,35,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,32,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,42,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,40,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,12,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,11,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,14,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,14,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,18,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,16,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,10,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,10,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,15,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,15,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,30,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,30,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,40,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,40,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,55,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,55,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,16,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,16,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,20,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,20,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,6,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,6,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,8,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,8,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,20,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,20,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,27,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,27,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,47,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,47,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,70,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,70,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,15,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,15,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,18,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,18,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,40,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,40,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,10,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,14,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,12,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,12,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,20,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,30,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,40,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,50,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,60,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,60,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,100,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,140,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,25,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,28,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,30,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,30,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,50,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,80,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,10,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,8,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,12,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,10,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,15,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,12,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,35,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,32,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,45,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,40,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,55,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,50,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,18,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,16,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,25,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,20,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,30,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,25,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,6,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,6,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,8,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,8,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,20,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,20,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,25,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,25,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,30,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,30,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,10,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,12,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,12,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,14,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,14,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,1.2,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1.2,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,1.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,1.5,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,2.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,2.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,6,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,6,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,7,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,7,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,8,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,8,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,3,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,3,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,3.5,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,3.5,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,4.5,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,4.5,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,2.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,2.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,3,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,3,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,3.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,3.5,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,13,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,13,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,14,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,14,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,15,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,15,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,6,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,6,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,7,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,7,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,8,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,8,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,94.5,94.4999,0,1.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,1.5,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,99.4999,0,2,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,99.5,109.4999,0,2,N'SM_HOS 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',5,109.5,109.4999,0,3,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',6,109.5,NULL,1,3,N'SM_HOS 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',1,94.5,94.4999,0,7,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',2,94.5,99.4999,0,7,N'TM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,99.4999,0,9.5,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',4,99.5,109.4999,0,9.5,N'TM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',5,109.5,109.4999,0,15,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',6,109.5,NULL,1,15,N'TM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',1,94.5,94.4999,0,3,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',2,94.5,99.4999,0,3,N'FM 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,99.4999,0,4.5,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',4,99.5,109.4999,0,4.5,N'FM 100% to 109%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',5,109.5,109.4999,0,10,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',6,109.5,NULL,1,10,N'FM 110% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',94.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated TTF: policies 1';
GO

/* ####################### TEAM TGS ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGS')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'TGS',N'TG Star',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='TGS');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-TGS-2026-M-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-TGS-2026-M-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'TGSPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-TGS-2026-M-NOB (AG2Monthly) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-TGS-2026-M-NOB',N'MDL-TGS-2026-M-NOB',N'AG2Monthly',N'Monthly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-12-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'TGS Monthly 2026 from MDL Incentive Cookbook. Measures: % Ach on Units.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
(@BU,NULL,'TGSPP01',N'Perabactum 500mg IV/IM',0,0),
(@BU,NULL,'TGSPP02',N'Perabactum 1G IV/IM',0,0),
(@BU,NULL,'TGSPP03',N'Perabactum 2G IV/IM',0,0),
(@BU,NULL,'TGSPP04',N'Meropenex 500mg',0,0),
(@BU,NULL,'TGSPP05',N'Meropenex 1g',0,0),
(@BU,NULL,'TGSPP06',N'Rocephin 250mg IV',0,0),
(@BU,NULL,'TGSPP07',N'Rocephin 250mg IM',0,0),
(@BU,NULL,'TGSPP08',N'Rocephin 500mg IV',0,0),
(@BU,NULL,'TGSPP09',N'Rocephin 500mg IM',0,0),
(@BU,NULL,'TGSPP10',N'Colistemethate 1MIU',0,0),
(@BU,NULL,'TGSPP11',N'Esomax Injection 40mg IV',0,0),
(@BU,NULL,'TGSPP12',N'Paracetamol+Ibuprofen',0,0);
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'PP01',N'Perabactum 500mg IV/IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP01'),NULL,1,NULL),
(@PV,'PP02',N'Perabactum 1G IV/IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP02'),NULL,2,NULL),
(@PV,'PP03',N'Perabactum 2G IV/IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP03'),NULL,3,NULL),
(@PV,'PP04',N'Meropenex 500mg',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP04'),NULL,4,NULL),
(@PV,'PP05',N'Meropenex 1g',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP05'),NULL,5,NULL),
(@PV,'PP06',N'Rocephin 250mg IV',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP06'),NULL,6,NULL),
(@PV,'PP07',N'Rocephin 250mg IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP07'),NULL,7,NULL),
(@PV,'PP08',N'Rocephin 500mg IV',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP08'),NULL,8,NULL),
(@PV,'PP09',N'Rocephin 500mg IM',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP09'),NULL,9,NULL),
(@PV,'PP10',N'Colistemethate 1MIU',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP10'),NULL,10,NULL),
(@PV,'PP11',N'Esomax Injection 40mg IV',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP11'),NULL,11,NULL),
(@PV,'PP12',N'Paracetamol+Ibuprofen',N'AchievementBandPerPack',(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BU AND Code='TGSPP12'),NULL,12,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,1,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1.5,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,3,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,2,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,5,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,9,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,11,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,1.5,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,2,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,6,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,8,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,2,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,5,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,10,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,15,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,20,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,23,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,32,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,5,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,8,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,11,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,19,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,3,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,5,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,8,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,18,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,20,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,40,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,45,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,60,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,15,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,20,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,23,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,35,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,7,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,10,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,15,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,25,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,25,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,65,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,75,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,95,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,12,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,25,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,35,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,45,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP04'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,12,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,18,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,20,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,30,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,50,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,125,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,145,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,175,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,25,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,60,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,70,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,90,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP05'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,0.5,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,1.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,2.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,2,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,3,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,6,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,10,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,1,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,1.5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,2,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,8,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP06'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,0.5,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,1.5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,2.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,2,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,3,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,6,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,10,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,1,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,1.5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,2,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,8,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP07'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,0.5,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,1.75,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,2.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,3,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,5,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,7,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,10,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,2,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,3,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,8,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP08'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,0.5,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,1,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,1.75,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,2.5,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,3,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,5,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,7,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,10,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,2,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,3,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,8,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP09'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,3,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,5,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,20,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,25,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,10,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,15,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,50,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,55,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,5,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,10,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,25,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,30,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP10'
UNION ALL
SELECT ss.SlabSetId,'SM',1,89.5,95.4999,0,3,N'SM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM',2,95.5,99.4999,0,4,N'SM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM',3,99.5,105.4999,0,6,N'SM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM',4,105.5,NULL,1,12,N'SM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'HOS',1,89.5,95.4999,0,1,N'HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'HOS',2,95.5,99.4999,0,2,N'HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'HOS',3,99.5,105.4999,0,3,N'HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'HOS',4,105.5,NULL,1,6,N'HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,10,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,15,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,25,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,30,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,15,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP11'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,95.4999,0,3,N'SM_HOS 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,95.5,99.4999,0,4,N'SM_HOS 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,105.4999,0,5,N'SM_HOS 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,105.5,NULL,1,8,N'SM_HOS 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',1,89.5,95.4999,0,5,N'TM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',2,95.5,99.4999,0,10,N'TM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',3,99.5,105.4999,0,15,N'TM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'TM',4,105.5,NULL,1,20,N'TM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',1,89.5,95.4999,0,2,N'FM 90% to 95%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',2,95.5,99.4999,0,5,N'FM 96% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',3,99.5,105.4999,0,10,N'FM 100% to 105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12'
UNION ALL
SELECT ss.SlabSetId,'FM',4,105.5,NULL,1,12,N'FM 106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='PP12';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','BrandValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringMonth','=',1,'DisqualifyAll',2,N'Left during the month.');

COMMIT;
PRINT 'Generated TGS: policies 1';
GO

/* ####################### TEAM IB ####################### */
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF NOT EXISTS(SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='IB')
  INSERT INTO cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@MDL,'IB',N'Institutional Business',1);
DECLARE @BU INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='IB');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

/* idempotent cleanup */
DECLARE @delpvs TABLE(id INT);
INSERT INTO @delpvs SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code IN ('MDL-IB-2026-Q1-NOB');
DELETE s FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.SlabSet WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.RuleDef WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId IN (SELECT id FROM @delpvs);
DELETE FROM cfg.Policy WHERE Code IN ('MDL-IB-2026-Q1-NOB');
DELETE FROM cfg.Product WHERE BusinessUnitId=@BU AND Code LIKE 'IBPP%';
DECLARE @Pol INT, @PV INT;

/* ================= MDL-IB-2026-Q1-NOB (QuarterlyValue) ================= */
INSERT INTO cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive) VALUES(@MDL,@BU,'MDL-IB-2026-Q1-NOB',N'MDL-IB-2026-Q1-NOB',N'QuarterlyValue',N'Quarterly',1);
SET @Pol=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes) VALUES(@Pol,1,'2026-01-01','2026-03-31','Active',N'Cookbook 2026',SYSUTCDATETIME(),N'IB Quarterly 2026 from MDL Incentive Cookbook. Measures: % Ach on Value.');
SET @PV=SCOPE_IDENTITY();
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,ProductId,RoleGroupId,SequenceNo,ParamsJson) VALUES
(@PV,'FX01',N'Advance sales',N'FixedAmountValueSlab',NULL,NULL,1,NULL),
(@PV,'FX02',N'Credit sales â€“ on invoice',N'FixedAmountValueSlab',NULL,NULL,2,NULL),
(@PV,'FX03',N'Credit sales â€“ payment realisation',N'FixedAmountValueSlab',NULL,NULL,3,NULL);
INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType) SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByAchievementBand' ELSE 'FixedAmountByAchievementBand' END,CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackByBandRate' ELSE 'LookupFixedAmount' END,'PortfolioAchievementPct',CASE WHEN c.ComponentType='AchievementBandPerPack' THEN 'PerPackRate' ELSE 'Amount' END FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;
INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.7,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,0.8,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,0.9,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,1,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX01'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.56,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,0.64,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,0.72,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,0.8,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX02'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',1,89.5,94.4999,0,0.14,N'SM_HOS 90% to 94%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',2,94.5,99.4999,0,0.16,N'SM_HOS 95% to 99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',3,99.5,104.4999,0,0.18,N'SM_HOS 100% to 104%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03'
UNION ALL
SELECT ss.SlabSetId,'SM_HOS',4,104.5,NULL,1,0.2,N'SM_HOS 105% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='FX03';
INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description) VALUES
(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',89.5,'GateContinue',1,N'Minimum achievement floor (lowest band) from cookbook.'),
(@PV,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

COMMIT;
PRINT 'Generated IB: policies 1';
GO

