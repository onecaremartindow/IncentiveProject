USE IncentiveEngine;
SET NOCOUNT ON;
GO

/* Cleanup prior BH-1 real load (idempotent) - remove child rows before parents */
DECLARE @MDLc INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @PVold INT=(SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code='MDL-QTR-2026' AND pv.VersionNo=2);
DECLARE @perOld INT=(SELECT PeriodId FROM cfg.Period WHERE CompanyId=@MDLc AND Code='Q1-2026-BH1');
/* result artifacts for BH-1 employees (any run) */
DELETE d FROM calc.CalculationResultDetail d JOIN calc.CalculationResult r ON r.ResultId=d.ResultId JOIN calc.Employee e ON e.EmployeeId=r.EmployeeId WHERE e.Code LIKE 'BH1-%';
DELETE lg FROM audit.ExecutionLog lg JOIN calc.CalculationResult r ON r.ResultId=lg.ResultId JOIN calc.Employee e ON e.EmployeeId=r.EmployeeId WHERE e.Code LIKE 'BH1-%';
DELETE r FROM calc.CalculationResult r JOIN calc.Employee e ON e.EmployeeId=r.EmployeeId WHERE e.Code LIKE 'BH1-%';
DELETE sa FROM calc.SalesActual sa JOIN calc.Employee e ON e.EmployeeId=sa.EmployeeId WHERE e.Code LIKE 'BH1-%';
DELETE FROM calc.Employee WHERE CompanyId=@MDLc AND Code LIKE 'BH1-%';
/* runs for the BH-1 period */
IF @perOld IS NOT NULL BEGIN
  DELETE lg FROM audit.ExecutionLog lg JOIN calc.ExecutionRun run ON run.RunId=lg.RunId WHERE run.PeriodId=@perOld;
  DELETE FROM calc.ExecutionRun WHERE PeriodId=@perOld;
END
IF @PVold IS NOT NULL BEGIN
  DELETE FROM cfg.Slab WHERE SlabSetId IN (SELECT SlabSetId FROM cfg.SlabSet WHERE PolicyVersionId=@PVold);
  DELETE FROM cfg.SlabSet WHERE PolicyVersionId=@PVold;
  DELETE FROM cfg.RuleDef WHERE PolicyVersionId=@PVold;
  DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId=@PVold;
  DELETE FROM cfg.PolicyVersion WHERE PolicyVersionId=@PVold;
END
DELETE FROM cfg.Product WHERE Code IN ('DUVEL-R','DOWTOR-R','PRELIN-R','OTHER-BH1');
IF @perOld IS NOT NULL DELETE FROM cfg.Period WHERE PeriodId=@perOld;
GO

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @BH1 INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='BH-1');
DECLARE @Pol INT=(SELECT PolicyId FROM cfg.Policy WHERE Code='MDL-QTR-2026');
DECLARE @RG_TM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT=(SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');
DECLARE @role_TM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='TM');
DECLARE @role_FM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='FM');
DECLARE @role_SM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='SM');
DECLARE @fam_DU INT=(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@BH1 AND Code='DUVEL');
DECLARE @fam_DO INT=(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@BH1 AND Code='DOWTOR');
DECLARE @fam_PR INT=(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@BH1 AND Code='PRELIN_L');

INSERT INTO cfg.Period(CompanyId,PeriodType,Code,Name,StartDate,EndDate,FollowUpMonthStart,FollowUpMonthEnd)
VALUES(@MDL,'Quarter','Q1-2026-BH1',N'Q1 2026 BH-1 (real)','2026-01-01','2026-03-31','2026-04-01','2026-04-30');
DECLARE @per INT=SCOPE_IDENTITY();

INSERT INTO cfg.Product(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch) VALUES
 (@BH1,@fam_DU,'DUVEL-R',N'Duvel Plus & XR Range (BH1 Q1)',1,0),
 (@BH1,@fam_DO,'DOWTOR-R',N'Dowtor Range (BH1 Q1)',1,0),
 (@BH1,@fam_PR,'PRELIN-R',N'Prelin 50/100 (BH1 Q1)',1,0),
 (@BH1,NULL,'OTHER-BH1',N'Other Portfolio (non-focus, excl. new)',0,0);
DECLARE @pDU INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='DUVEL-R');
DECLARE @pDO INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='DOWTOR-R');
DECLARE @pPR INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='PRELIN-R');
DECLARE @pOT INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='OTHER-BH1');

INSERT INTO cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,ApprovedAt,Notes)
VALUES(@Pol,2,'2026-01-01','2026-03-31','Active',N'BH-1 Q1 2026',SYSUTCDATETIME(),
  N'BH-1 Q1 2026 real load: Total Portfolio=all non-new products; per-brand Observation Month (quant); rounding bands.');
DECLARE @PV INT=SCOPE_IDENTITY();

/* Components: quant requires Observation Month (per brand); qual uses GOLM+GOLQ (OB configurable-off) */
INSERT INTO cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,RoleGroupId,SequenceNo,ParamsJson) VALUES
 (@PV,'QUANT_TM',N'Quantitative - TM/STM/AFM','FixedAmountValueSlab',@RG_TM,1,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
 (@PV,'QUANT_FM',N'Quantitative - FM/SFM','FixedAmountValueSlab',@RG_FM,1,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
 (@PV,'QUANT_SM',N'Quantitative - SM/SSM & HOS','FixedAmountValueSlab',@RG_SM,1,N'{"brandThreshold":94.5,"requireObservation":1,"obThreshold":89.5}'),
 (@PV,'QUAL_TM',N'Qualitative UCC - TM/STM/AFM','QualitativeUCC',@RG_TM,2,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}'),
 (@PV,'QUAL_FM',N'Qualitative UCC - FM/SFM','QualitativeUCC',@RG_FM,2,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}'),
 (@PV,'QUAL_SM',N'Qualitative UCC - SM/SSM & HOS','QualitativeUCC',@RG_SM,2,N'{"brandThreshold":14.5,"requireObservation":0,"obThreshold":89.5}');

INSERT INTO cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType)
SELECT @PV,c.ComponentId,'SS_'+c.Code,c.Name,'FixedAmountByAchievementBand','LookupFixedAmount','PortfolioAchievementPct','Amount'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;

INSERT INTO cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,Effect,SequenceNo,Description)
VALUES(@PV,NULL,'Eligibility','Portfolio','PortfolioValueAchPct','>=',94.5,'GateContinue',1,
  N'Total Portfolio value achievement (rounds to 95%) gates both quant & qual.'),
 (@PV,NULL,'Disqualification','Employee','LeftDuringQuarter','=',1,'DisqualifyAll',2,N'Left during the quarter.');

INSERT INTO cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,Label)
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,50000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,75000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,100000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,150000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,25000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,50000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,75000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,22500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,30000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,45000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,40000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,100000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,125000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,150000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,20000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,50000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,62500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,75000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,12000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,30000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,37500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,45000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,30000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,125000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,150000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,175000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,62500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,75000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,87500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,9000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,45000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,52500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUANT_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,15000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,25000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,35000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,50000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,7500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,12500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,17500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,25000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,4500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,7500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,10500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,15000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_TM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,10000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,50000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,75000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,100000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,5000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,25000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,37500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,50000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,3000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,15000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,22500,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,30000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_FM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',1,94.5,99.4999,0,5000,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',2,99.5,100.4999,0,75000,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',3,100.5,105.4999,0,100000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ALL_THREE',4,105.5,NULL,0,125000,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',1,94.5,99.4999,0,2500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',2,99.5,100.4999,0,37500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',3,100.5,105.4999,0,50000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'TWO',4,105.5,NULL,0,62500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',1,94.5,99.4999,0,1500,N'95%-99%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',2,99.5,100.4999,0,22500,N'100%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',3,100.5,105.4999,0,30000,N'101%-105%' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM'
UNION ALL
SELECT ss.SlabSetId,'ONE',4,105.5,NULL,0,37500,N'106% & Above' FROM cfg.SlabSet ss JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId WHERE c.PolicyVersionId=@PV AND c.Code='QUAL_SM';
GO

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @BH1 INT=(SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='BH-1');
DECLARE @per INT=(SELECT PeriodId FROM cfg.Period WHERE CompanyId=@MDL AND Code='Q1-2026-BH1');
DECLARE @pDU INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='DUVEL-R');
DECLARE @pDO INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='DOWTOR-R');
DECLARE @pPR INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='PRELIN-R');
DECLARE @pOT INT=(SELECT ProductId FROM cfg.Product WHERE BusinessUnitId=@BH1 AND Code='OTHER-BH1');
DECLARE @role_TM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='TM');
DECLARE @role_FM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='FM');
DECLARE @role_SM INT=(SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='SM');

DECLARE @isIdent BIT=(SELECT is_identity FROM sys.columns WHERE object_id=OBJECT_ID('calc.Employee') AND name='EmployeeId');
DECLARE @base INT=(SELECT ISNULL(MAX(EmployeeId),0) FROM calc.Employee);
IF @isIdent=1 SET IDENTITY_INSERT calc.Employee ON;
INSERT INTO calc.Employee(EmployeeId,CompanyId,Code,Name,RoleId,PrimaryBusinessUnitId,ManagesTwoTeams)
SELECT @base + ROW_NUMBER() OVER (ORDER BY (SELECT 1)), @MDL, v.code, v.name,
  CASE v.role WHEN 'TM' THEN @role_TM WHEN 'FM' THEN @role_FM ELSE @role_SM END, @BH1, 0
FROM (VALUES
('BH1-1',N'Syed Raza Ali','SM'),
('BH1-2',N'Nazar Iqbal','FM'),
('BH1-3',N'Vacant','TM'),
('BH1-4',N'Shazil','TM'),
('BH1-5',N'Muhammad Zohaib Anwar','TM'),
('BH1-6',N'Muhammad Sohaib Younus','TM'),
('BH1-7',N'Shaikh Yasir','TM'),
('BH1-8',N'Muzammil Siddiqui','FM'),
('BH1-9',N'Osama Malik','TM'),
('BH1-10',N'Muhammad Ahad','TM'),
('BH1-11',N'Muhammad Samad Siddique','TM'),
('BH1-12',N'Basit Khan','TM'),
('BH1-13',N'Muhammad Ali','TM'),
('BH1-14',N'Saeed Ahmed Khan','FM'),
('BH1-15',N'Habib Ur Rehman','TM'),
('BH1-16',N'Usama Arain','TM'),
('BH1-17',N'Muhammad Hamza Khan','TM'),
('BH1-18',N'Muhammad Farooque Khan','TM'),
('BH1-19',N'Muddasir Ali','TM'),
('BH1-20',N'Adil Ali','FM'),
('BH1-21',N'Ali Raza','TM'),
('BH1-22',N'Abdul Rafio','TM'),
('BH1-23',N'Ali Akbar','TM'),
('BH1-24',N'Kamran Ali Soomro','TM'),
('BH1-25',N'Noushad Ali','TM'),
('BH1-26',N'Ghazanfer Zaman','FM'),
('BH1-27',N'Sharoon Yousaf','TM'),
('BH1-28',N'Muhammad Jan','TM'),
('BH1-29',N'Muhammad Imran','SM'),
('BH1-30',N'Syed Ali Ahmar Abidi','FM'),
('BH1-31',N'Umer Saleem','TM'),
('BH1-32',N'Fahad Sadique','TM'),
('BH1-33',N'Muhammad Ahmad','FM'),
('BH1-34',N'Anwar Ul Haq','TM'),
('BH1-35',N'Bilal Ahmad','TM'),
('BH1-36',N'Muhammad Azhar','TM'),
('BH1-37',N'Irfan Ahmad','TM'),
('BH1-38',N'Abdal Walika','FM'),
('BH1-39',N'Muhammad Zain','TM'),
('BH1-40',N'Muhammad Haris Mukhtiar','TM'),
('BH1-41',N'Waris Baig','TM'),
('BH1-42',N'Aman Ullah','TM'),
('BH1-43',N'WAQAR AHMED SHAIKH','SM'),
('BH1-44',N'Sagheer Ahmad Alvi','FM'),
('BH1-45',N'Ahmad Attique','TM'),
('BH1-46',N'Saheban Tahir','TM'),
('BH1-47',N'Mudassar Shahbir','TM'),
('BH1-48',N'Afzaal Ahmed','TM'),
('BH1-49',N'Muhammad Bilal Rasheed','TM'),
('BH1-50',N'Assad Abbas','TM'),
('BH1-51',N'Shoaib Akram','FM'),
('BH1-52',N'Albeer Shahid ','TM'),
('BH1-53',N'Syed Rizwan Ali Kazmi','TM'),
('BH1-54',N'Mohsin Rafaqat','TM'),
('BH1-55',N'Shoaib Ahmad Khan','TM'),
('BH1-56',N'MUHAMMAD AFZAL','TM'),
('BH1-57',N'Tauqeer Ahmad','FM'),
('BH1-58',N'Noshad Saleem Bajwa','TM'),
('BH1-59',N'Ghulam Sajjad','TM'),
('BH1-60',N'Zeeshan Mubarak','TM'),
('BH1-61',N'Waqar Younas','TM'),
('BH1-62',N'Muhammad Awais','TM'),
('BH1-63',N'Shahzad Ali','FM'),
('BH1-64',N'Muhammad Hamid','TM'),
('BH1-65',N'Muhammad Mohsin','TM'),
('BH1-66',N'Muhammad Nouman Saeed','TM'),
('BH1-67',N'Adeel','TM'),
('BH1-68',N'Muhammad Bilal','SM'),
('BH1-69',N'Muhammad Shoaib','FM'),
('BH1-70',N'Nizar Ali','TM'),
('BH1-71',N'Shahrukh Jutt','TM'),
('BH1-72',N'Muhammad Noman Ayub','TM'),
('BH1-73',N'Muhammad Hamza','TM'),
('BH1-74',N'Aamir Sohail','TM'),
('BH1-75',N'Imran','FM'),
('BH1-76',N'Huzaifa Sajid','TM'),
('BH1-77',N'Touqeer Ahmed','TM'),
('BH1-78',N'Faizan Sarwar','TM'),
('BH1-79',N'Amjad Khan','FM'),
('BH1-80',N'Vacant','TM'),
('BH1-81',N'Kashif Sharafat','TM'),
('BH1-82',N'Muhammad Asad Awan','TM'),
('BH1-83',N'Muhammad Yousaf','TM'),
('BH1-84',N'Asif Rashid','TM'),
('BH1-85',N'Muhammad Waqas Farooqi','TM'),
('BH1-86',N'SYED QAISAR SHAH','FM'),
('BH1-87',N'Sher Ali','TM'),
('BH1-88',N'Imran Khan','TM'),
('BH1-89',N'Sajjad Ahmad','TM'),
('BH1-90',N'Sohail Ahmad','TM'),
('BH1-91',N'Qaiser Ali','TM')
) v(code,name,role);
IF @isIdent=1 SET IDENTITY_INSERT calc.Employee OFF;
INSERT INTO calc.SalesActual(PeriodId,EmployeeId,ProductId,TargetValue,ActualValue,PrevQtrAvgMonthlyValue,FollowUpMonthValue,HasPositiveGolmAllMonths,UccGolqPct)
SELECT @per, e.EmployeeId,
  CASE v.slot WHEN 'DU' THEN @pDU WHEN 'DO' THEN @pDO WHEN 'PR' THEN @pPR ELSE @pOT END,
  v.tgt, v.act, v.prev, v.fu, v.golm, v.golq
FROM (VALUES
('BH1-1','DU',11215641.0,12268486.0,4089495.33,4890430.0,0,12.03),
('BH1-1','DO',10906209.0,9802232.0,3267410.67,3506886.0,0,-1.5),
('BH1-1','PR',3641155.0,2624103.0,874701.0,1114319.0,0,-8.97),
('BH1-1','OT',847293.0,881865.0,NULL,NULL,NULL,NULL),
('BH1-2','DU',2768808.0,2842107.0,947369.0,957716.0,1,23.33),
('BH1-2','DO',1822790.0,1199712.0,399904.0,399333.0,0,0.18),
('BH1-2','PR',466457.0,272293.0,90764.33,93165.0,0,-11.46),
('BH1-2','OT',183277.0,108321.0,NULL,NULL,NULL,NULL),
('BH1-3','DU',877587.0,944196.0,314732.0,245253.0,0,10.29),
('BH1-3','DO',419310.0,292074.0,97358.0,71738.0,1,9.45),
('BH1-3','PR',148215.0,76671.0,25557.0,31691.0,0,-30.0),
('BH1-3','OT',41217.0,33425.0,NULL,NULL,NULL,NULL),
('BH1-4','DU',459826.0,433734.0,144578.0,153834.0,0,26.42),
('BH1-4','DO',414092.0,328503.0,109501.0,124572.0,0,-2.01),
('BH1-4','PR',69242.0,36866.0,12288.67,8998.0,0,-25.71),
('BH1-4','OT',88053.0,66345.0,NULL,NULL,NULL,NULL),
('BH1-5','DU',394236.0,333020.0,111006.67,150093.0,1,19.64),
('BH1-5','DO',312979.0,206454.0,68818.0,73624.0,0,-8.27),
('BH1-5','PR',92732.0,49428.0,16476.0,16528.0,0,5.88),
('BH1-5','OT',21899.0,5186.0,NULL,NULL,NULL,NULL),
('BH1-6','DU',669470.0,675502.0,225167.33,276820.0,0,-17.21),
('BH1-6','DO',377248.0,272325.0,90775.0,97775.0,0,-34.57),
('BH1-6','PR',101457.0,72403.0,24134.33,26903.0,0,-32.43),
('BH1-6','OT',17909.0,2186.0,NULL,NULL,NULL,NULL),
('BH1-7','DU',367689.0,455655.0,151885.0,131716.0,1,95.74),
('BH1-7','DO',299161.0,100356.0,33452.0,31624.0,0,51.67),
('BH1-7','PR',54811.0,36925.0,12308.33,9045.0,0,57.69),
('BH1-7','OT',14199.0,1179.0,NULL,NULL,NULL,NULL),
('BH1-8','DU',2677811.0,2685353.0,895117.67,973573.0,1,26.44),
('BH1-8','DO',2537519.0,2744539.0,914846.33,955747.0,0,3.46),
('BH1-8','PR',750130.0,642060.0,214020.0,309273.0,0,4.66),
('BH1-8','OT',62667.0,54948.0,NULL,NULL,NULL,NULL),
('BH1-9','DU',535225.0,608198.0,202732.67,213264.0,1,40.0),
('BH1-9','DO',358836.0,559791.0,186597.0,186089.0,0,0.88),
('BH1-9','PR',146648.0,124806.0,41602.0,42366.0,1,31.25),
('BH1-9','OT',14238.0,2496.0,NULL,NULL,NULL,NULL),
('BH1-10','DU',378250.0,387960.0,129320.0,189164.0,0,9.33),
('BH1-10','DO',573757.0,434993.0,144997.67,183452.0,0,-15.28),
('BH1-10','PR',85683.0,113638.0,37879.33,42874.0,0,-9.09),
('BH1-10','OT',10628.0,12556.0,NULL,NULL,NULL,NULL),
('BH1-11','DU',524197.0,620994.0,206998.0,211152.0,1,26.53),
('BH1-11','DO',608524.0,776692.0,258897.33,271446.0,0,12.79),
('BH1-11','PR',274952.0,260968.0,86989.33,108169.0,0,0.0),
('BH1-11','OT',12027.0,24981.0,NULL,NULL,NULL,NULL),
('BH1-12','DU',611123.0,693128.0,231042.67,245459.0,0,29.75),
('BH1-12','DO',663594.0,730207.0,243402.33,250953.0,0,12.0),
('BH1-12','PR',112866.0,98624.0,32874.67,37322.0,1,7.69),
('BH1-12','OT',15096.0,11743.0,NULL,NULL,NULL,NULL),
('BH1-13','DU',629016.0,375073.0,125024.33,114534.0,0,17.39),
('BH1-13','DO',332808.0,242856.0,80952.0,63807.0,0,-3.19),
('BH1-13','PR',129981.0,44024.0,14674.67,78542.0,0,-13.64),
('BH1-13','OT',10678.0,3172.0,NULL,NULL,NULL,NULL),
('BH1-14','DU',2845060.0,3536410.0,1178803.33,1475027.0,0,-12.01),
('BH1-14','DO',3634202.0,3853768.0,1284589.33,1366475.0,0,-9.39),
('BH1-14','PR',911100.0,1020289.0,340096.33,366243.0,0,-22.21),
('BH1-14','OT',313178.0,349075.0,NULL,NULL,NULL,NULL),
('BH1-15','DU',494826.0,574883.0,191627.67,221046.0,0,3.97),
('BH1-15','DO',702590.0,765265.0,255088.33,265706.0,0,-9.97),
('BH1-15','PR',202803.0,218842.0,72947.33,67924.0,0,-9.8),
('BH1-15','OT',29279.0,25396.0,NULL,NULL,NULL,NULL),
('BH1-16','DU',556888.0,624594.0,208198.0,230979.0,0,-34.96),
('BH1-16','DO',644077.0,673698.0,224566.0,234680.0,0,-35.28),
('BH1-16','PR',132330.0,144319.0,48106.33,62858.0,0,-48.17),
('BH1-16','OT',17133.0,43806.0,NULL,NULL,NULL,NULL),
('BH1-17','DU',646845.0,885919.0,295306.33,361883.0,0,-22.18),
('BH1-17','DO',597893.0,599929.0,199976.33,212387.0,0,-21.38),
('BH1-17','PR',229201.0,254375.0,84791.67,83789.0,0,-38.89),
('BH1-17','OT',72307.0,73203.0,NULL,NULL,NULL,NULL),
('BH1-18','DU',543213.0,707062.0,235687.33,297957.0,0,-4.69),
('BH1-18','DO',696631.0,753897.0,251299.0,273390.0,0,-3.65),
('BH1-18','PR',140384.0,182685.0,60895.0,58900.0,0,-12.9),
('BH1-18','OT',12609.0,10432.0,NULL,NULL,NULL,NULL),
('BH1-19','DU',603288.0,743952.0,247984.0,363162.0,1,17.99),
('BH1-19','DO',993011.0,1060979.0,353659.67,380312.0,1,19.5),
('BH1-19','PR',206382.0,220068.0,73356.0,92772.0,1,39.76),
('BH1-19','OT',181850.0,196238.0,NULL,NULL,NULL,NULL),
('BH1-20','DU',2042699.0,2517202.0,839067.33,1082937.0,0,-4.69),
('BH1-20','DO',1986734.0,1616698.0,538899.33,514446.0,0,-13.4),
('BH1-20','PR',644875.0,350712.0,116904.0,172205.0,0,-14.43),
('BH1-20','OT',262476.0,373145.0,NULL,NULL,NULL,NULL),
('BH1-21','DU',257784.0,390510.0,130170.0,244960.0,0,42.86),
('BH1-21','DO',294648.0,171127.0,57042.33,80825.0,0,-1.06),
('BH1-21','PR',129759.0,14512.0,4837.33,16352.0,0,-17.39),
('BH1-21','OT',24820.0,53419.0,NULL,NULL,NULL,NULL),
('BH1-22','DU',655903.0,866774.0,288924.67,311735.0,1,28.08),
('BH1-22','DO',401903.0,201748.0,67249.33,37680.0,0,-10.96),
('BH1-22','PR',161637.0,45608.0,15202.67,14043.0,0,111.11),
('BH1-22','OT',27038.0,27685.0,NULL,NULL,NULL,NULL),
('BH1-23','DU',593496.0,696722.0,232240.67,265542.0,0,-0.66),
('BH1-23','DO',324510.0,218430.0,72810.0,55277.0,0,3.8),
('BH1-23','PR',70248.0,7985.0,2661.67,2463.0,0,200.0),
('BH1-23','OT',29947.0,35019.0,NULL,NULL,NULL,NULL),
('BH1-24','DU',238678.0,233075.0,77691.67,107412.0,0,66.67),
('BH1-24','DO',470320.0,487405.0,162468.33,151903.0,0,15.58),
('BH1-24','PR',154592.0,198070.0,66023.33,94314.0,0,90.62),
('BH1-24','OT',141457.0,236119.0,NULL,NULL,NULL,NULL),
('BH1-25','DU',296838.0,330121.0,110040.33,153288.0,0,38.46),
('BH1-25','DO',495353.0,537988.0,179329.33,188761.0,0,-0.51),
('BH1-25','PR',128639.0,84537.0,28179.0,45033.0,0,0.0),
('BH1-25','OT',39214.0,20903.0,NULL,NULL,NULL,NULL),
('BH1-26','DU',881263.0,687414.0,229138.0,401177.0,0,0.0),
('BH1-26','DO',924964.0,387515.0,129171.67,270885.0,0,0.0),
('BH1-26','PR',868593.0,338749.0,112916.33,173433.0,0,0.0),
('BH1-26','OT',25695.0,-3624.0,NULL,NULL,NULL,NULL),
('BH1-27','DU',396052.0,424262.0,141420.67,289819.0,0,-18.6),
('BH1-27','DO',416333.0,311445.0,103815.0,218010.0,0,7.14),
('BH1-27','PR',390615.0,317853.0,105951.0,116292.0,0,-28.17),
('BH1-27','OT',11749.0,-833.0,NULL,NULL,NULL,NULL),
('BH1-28','DU',485211.0,263152.0,87717.33,111358.0,0,0.0),
('BH1-28','DO',508631.0,76070.0,25356.67,52875.0,0,0.0),
('BH1-28','PR',477978.0,20896.0,6965.33,57141.0,0,0.0),
('BH1-28','OT',13946.0,-2791.0,NULL,NULL,NULL,NULL),
('BH1-29','DU',9444179.0,9862079.0,3287359.67,2625278.0,0,9.96),
('BH1-29','DO',5199676.0,5234925.0,1744975.0,1676155.0,0,11.76),
('BH1-29','PR',3941835.0,3584328.0,1194776.0,998743.0,0,11.77),
('BH1-29','OT',1188783.0,1019580.0,NULL,NULL,NULL,NULL),
('BH1-30','DU',1121836.0,1104252.0,368084.0,416438.0,1,17.08),
('BH1-30','DO',1314436.0,1795753.0,598584.33,623615.0,0,18.77),
('BH1-30','PR',907408.0,776322.0,258774.0,295518.0,0,12.67),
('BH1-30','OT',145340.0,144335.0,NULL,NULL,NULL,NULL),
('BH1-31','DU',563847.0,669161.0,223053.67,252771.0,1,17.7),
('BH1-31','DO',611363.0,844990.0,281663.33,324322.0,0,8.79),
('BH1-31','PR',377528.0,496550.0,165516.67,170281.0,0,26.5),
('BH1-31','OT',83850.0,125071.0,NULL,NULL,NULL,NULL),
('BH1-32','DU',557989.0,435091.0,145030.33,163667.0,0,16.33),
('BH1-32','DO',703073.0,950763.0,316921.0,299293.0,1,30.88),
('BH1-32','PR',529880.0,279772.0,93257.33,125237.0,0,1.6),
('BH1-32','OT',61490.0,19264.0,NULL,NULL,NULL,NULL),
('BH1-33','DU',6419657.0,7364297.0,2454765.67,1676590.0,0,8.78),
('BH1-33','DO',2822878.0,2508633.0,836211.0,689456.0,0,9.02),
('BH1-33','PR',1379348.0,817359.0,272453.0,271588.0,0,5.24),
('BH1-33','OT',881128.0,705832.0,NULL,NULL,NULL,NULL),
('BH1-34','DU',1336968.0,1464931.0,488310.33,408590.0,0,4.12),
('BH1-34','DO',683290.0,688697.0,229565.67,159650.0,0,10.83),
('BH1-34','PR',359295.0,84111.0,28037.0,32116.0,0,-28.89),
('BH1-34','OT',161463.0,92696.0,NULL,NULL,NULL,NULL),
('BH1-35','DU',2699038.0,2910580.0,970193.33,642407.0,0,12.77),
('BH1-35','DO',639691.0,484497.0,161499.0,151761.0,0,3.42),
('BH1-35','PR',315893.0,122098.0,40699.33,38615.0,0,4.88),
('BH1-35','OT',388855.0,216124.0,NULL,NULL,NULL,NULL),
('BH1-36','DU',1146134.0,1586056.0,528685.33,348790.0,0,8.56),
('BH1-36','DO',582979.0,513311.0,171103.67,138635.0,0,15.79),
('BH1-36','PR',289830.0,225824.0,75274.67,67955.0,1,8.91),
('BH1-36','OT',136258.0,132211.0,NULL,NULL,NULL,NULL),
('BH1-37','DU',1237517.0,1402730.0,467576.67,276803.0,0,9.36),
('BH1-37','DO',916918.0,822128.0,274042.67,239410.0,0,6.41),
('BH1-37','PR',414330.0,385326.0,128442.0,132902.0,0,30.28),
('BH1-37','OT',194552.0,264801.0,NULL,NULL,NULL,NULL),
('BH1-38','DU',1902686.0,1393530.0,464510.0,532250.0,1,7.68),
('BH1-38','DO',1062362.0,930539.0,310179.67,363084.0,0,9.58),
('BH1-38','PR',1655079.0,1990647.0,663549.0,431637.0,0,15.8),
('BH1-38','OT',162315.0,169413.0,NULL,NULL,NULL,NULL),
('BH1-39','DU',571311.0,638510.0,212836.67,254367.0,0,7.96),
('BH1-39','DO',315147.0,228210.0,76070.0,130213.0,0,-3.39),
('BH1-39','PR',427753.0,265217.0,88405.67,161654.0,0,25.91),
('BH1-39','OT',40938.0,17938.0,NULL,NULL,NULL,NULL),
('BH1-40','DU',392572.0,234759.0,78253.0,96559.0,0,29.2),
('BH1-40','DO',263468.0,316219.0,105406.33,111349.0,0,41.82),
('BH1-40','PR',389831.0,942020.0,314006.67,185042.0,0,6.11),
('BH1-40','OT',51126.0,50561.0,NULL,NULL,NULL,NULL),
('BH1-41','DU',383807.0,234135.0,78045.0,101849.0,0,-13.74),
('BH1-41','DO',220172.0,156043.0,52014.33,32350.0,0,-6.67),
('BH1-41','PR',317683.0,592487.0,197495.67,23858.0,0,58.93),
('BH1-41','OT',36357.0,77610.0,NULL,NULL,NULL,NULL),
('BH1-42','DU',554996.0,286126.0,95375.33,79475.0,0,6.02),
('BH1-42','DO',263575.0,230067.0,76689.0,89172.0,0,6.86),
('BH1-42','PR',519812.0,190923.0,63641.0,61083.0,0,-6.47),
('BH1-42','OT',33894.0,23304.0,NULL,NULL,NULL,NULL),
('BH1-43','DU',24451122.0,24211305.0,8070435.0,9269906.0,1,10.42),
('BH1-43','DO',10907547.0,10389688.0,3463229.33,3437263.0,0,11.77),
('BH1-43','PR',7517102.0,5479299.0,1826433.0,2289549.0,0,-2.78),
('BH1-43','OT',1021701.0,877754.0,NULL,NULL,NULL,NULL),
('BH1-44','DU',6784081.0,5818813.0,1939604.33,2418622.0,1,8.96),
('BH1-44','DO',4779694.0,4398404.0,1466134.67,1418611.0,0,8.18),
('BH1-44','PR',1880588.0,1271241.0,423747.0,531519.0,0,-1.77),
('BH1-44','OT',299473.0,182328.0,NULL,NULL,NULL,NULL),
('BH1-45','DU',655147.0,518662.0,172887.33,201783.0,1,21.11),
('BH1-45','DO',534833.0,556652.0,185550.67,196020.0,0,9.84),
('BH1-45','PR',237590.0,172956.0,57652.0,52115.0,0,9.01),
('BH1-45','OT',58935.0,9501.0,NULL,NULL,NULL,NULL),
('BH1-46','DU',689797.0,838449.0,279483.0,404406.0,0,20.35),
('BH1-46','DO',878781.0,565648.0,188549.33,196090.0,0,9.95),
('BH1-46','PR',276070.0,166656.0,55552.0,99357.0,0,-18.75),
('BH1-46','OT',30141.0,4231.0,NULL,NULL,NULL,NULL),
('BH1-47','DU',529208.0,350945.0,116981.67,161542.0,0,10.77),
('BH1-47','DO',452648.0,259205.0,86401.67,104638.0,0,-2.91),
('BH1-47','PR',187812.0,59879.0,19959.67,39618.0,0,4.69),
('BH1-47','OT',43489.0,19356.0,NULL,NULL,NULL,NULL),
('BH1-48','DU',1731815.0,1304439.0,434813.0,523841.0,0,-7.52),
('BH1-48','DO',924526.0,892764.0,297588.0,274341.0,0,-1.42),
('BH1-48','PR',407395.0,316261.0,105420.33,106083.0,0,-27.52),
('BH1-48','OT',37076.0,14904.0,NULL,NULL,NULL,NULL),
('BH1-49','DU',1881351.0,1817576.0,605858.67,698873.0,1,22.25),
('BH1-49','DO',1197204.0,1293689.0,431229.67,371276.0,0,15.66),
('BH1-49','PR',458067.0,409107.0,136369.0,155236.0,1,35.26),
('BH1-49','OT',31521.0,12695.0,NULL,NULL,NULL,NULL),
('BH1-50','DU',1296763.0,988742.0,329580.67,428177.0,0,5.72),
('BH1-50','DO',791702.0,830446.0,276815.33,276246.0,1,13.55),
('BH1-50','PR',313654.0,146382.0,48794.0,79110.0,0,-12.2),
('BH1-50','OT',98311.0,121641.0,NULL,NULL,NULL,NULL),
('BH1-51','DU',5495261.0,5625688.0,1875229.33,2368386.0,0,13.86),
('BH1-51','DO',1598491.0,1753285.0,584428.33,551205.0,0,15.82),
('BH1-51','PR',1626890.0,1383988.0,461329.33,463448.0,0,-3.67),
('BH1-51','OT',138333.0,67853.0,NULL,NULL,NULL,NULL),
('BH1-52','DU',1039925.0,1162517.0,387505.67,569792.0,0,21.0),
('BH1-52','DO',378646.0,434955.0,144985.0,99788.0,0,16.25),
('BH1-52','PR',436030.0,376779.0,125593.0,104670.0,0,-15.89),
('BH1-52','OT',29076.0,14456.0,NULL,NULL,NULL,NULL),
('BH1-53','DU',1425998.0,1436507.0,478835.67,627278.0,0,18.75),
('BH1-53','DO',387591.0,504088.0,168029.33,174537.0,0,15.45),
('BH1-53','PR',315109.0,385018.0,128339.33,99941.0,0,-3.9),
('BH1-53','OT',30329.0,26350.0,NULL,NULL,NULL,NULL),
('BH1-54','DU',1166649.0,1189929.0,396643.0,451373.0,0,-1.16),
('BH1-54','DO',402654.0,440765.0,146921.67,124472.0,0,5.0),
('BH1-54','PR',317235.0,229152.0,76384.0,67743.0,0,2.17),
('BH1-54','OT',49661.0,20603.0,NULL,NULL,NULL,NULL),
('BH1-55','DU',852890.0,713571.0,237857.0,363650.0,0,13.73),
('BH1-55','DO',221581.0,260030.0,86676.67,108434.0,0,21.05),
('BH1-55','PR',315109.0,196956.0,65652.0,105218.0,0,-9.09),
('BH1-55','OT',19250.0,5883.0,NULL,NULL,NULL,NULL),
('BH1-56','DU',1009799.0,1123164.0,374388.0,356293.0,0,8.45),
('BH1-56','DO',208019.0,113447.0,37815.67,43974.0,0,14.67),
('BH1-56','PR',243407.0,196083.0,65361.0,85876.0,0,12.4),
('BH1-56','OT',10017.0,561.0,NULL,NULL,NULL,NULL),
('BH1-57','DU',5960899.0,6451174.0,2150391.33,2221730.0,0,17.49),
('BH1-57','DO',1643461.0,1507108.0,502369.33,578554.0,0,19.02),
('BH1-57','PR',1650159.0,1498571.0,499523.67,750444.0,0,4.84),
('BH1-57','OT',105951.0,73760.0,NULL,NULL,NULL,NULL),
('BH1-58','DU',1017349.0,1093609.0,364536.33,451226.0,0,22.46),
('BH1-58','DO',402239.0,429989.0,143329.67,80783.0,0,51.61),
('BH1-58','PR',406836.0,254847.0,84949.0,75093.0,0,6.13),
('BH1-58','OT',26945.0,18191.0,NULL,NULL,NULL,NULL),
('BH1-59','DU',824509.0,930426.0,310142.0,254218.0,0,11.41),
('BH1-59','DO',278649.0,239841.0,79947.0,98198.0,0,23.17),
('BH1-59','PR',257054.0,368026.0,122675.33,161676.0,0,23.0),
('BH1-59','OT',25608.0,11261.0,NULL,NULL,NULL,NULL),
('BH1-60','DU',611224.0,577745.0,192581.67,244563.0,0,9.66),
('BH1-60','DO',426953.0,376685.0,125561.67,148079.0,0,10.32),
('BH1-60','PR',343745.0,249263.0,83087.67,136626.0,0,-8.81),
('BH1-60','OT',16883.0,19169.0,NULL,NULL,NULL,NULL),
('BH1-61','DU',621090.0,1057120.0,352373.33,226933.0,0,17.28),
('BH1-61','DO',244678.0,245315.0,81771.67,149142.0,0,0.0),
('BH1-61','PR',237591.0,312979.0,104326.33,175101.0,0,18.75),
('BH1-61','OT',18759.0,5674.0,NULL,NULL,NULL,NULL),
('BH1-62','DU',2886727.0,2792274.0,930758.0,1044790.0,0,22.8),
('BH1-62','DO',290942.0,215278.0,71759.33,102352.0,0,12.17),
('BH1-62','PR',404933.0,313456.0,104485.33,201948.0,0,-1.77),
('BH1-62','OT',17756.0,19465.0,NULL,NULL,NULL,NULL),
('BH1-63','DU',6210881.0,6315630.0,2105210.0,2261168.0,0,6.36),
('BH1-63','DO',2885901.0,2730891.0,910297.0,888893.0,1,11.85),
('BH1-63','PR',2359465.0,1325499.0,441833.0,544138.0,0,-8.34),
('BH1-63','OT',477944.0,553813.0,NULL,NULL,NULL,NULL),
('BH1-64','DU',1414115.0,1520383.0,506794.33,544447.0,1,17.97),
('BH1-64','DO',581099.0,459076.0,153025.33,172936.0,0,14.54),
('BH1-64','PR',577310.0,283509.0,94503.0,128216.0,0,-6.02),
('BH1-64','OT',259259.0,346515.0,NULL,NULL,NULL,NULL),
('BH1-65','DU',1808495.0,1563976.0,521325.33,619890.0,0,2.69),
('BH1-65','DO',853880.0,891547.0,297182.33,305757.0,1,12.7),
('BH1-65','PR',834701.0,479577.0,159859.0,165098.0,0,-6.22),
('BH1-65','OT',132130.0,141850.0,NULL,NULL,NULL,NULL),
('BH1-66','DU',1401827.0,1863956.0,621318.67,665976.0,0,8.05),
('BH1-66','DO',693804.0,571257.0,190419.0,199019.0,0,6.64),
('BH1-66','PR',571940.0,386016.0,128672.0,170371.0,0,-7.46),
('BH1-66','OT',58686.0,59005.0,NULL,NULL,NULL,NULL),
('BH1-67','DU',1586444.0,1367315.0,455771.67,430855.0,0,-1.32),
('BH1-67','DO',757118.0,809011.0,269670.33,211181.0,0,13.73),
('BH1-67','PR',375514.0,176397.0,58799.0,80453.0,0,-15.14),
('BH1-67','OT',27869.0,6443.0,NULL,NULL,NULL,NULL),
('BH1-68','DU',19436894.0,18907071.0,6302357.0,9626956.0,0,4.08),
('BH1-68','DO',12209473.0,10005070.0,3335023.33,3426899.0,0,4.06),
('BH1-68','PR',9671980.0,8189880.0,2729960.0,3371529.0,0,-6.28),
('BH1-68','OT',4827133.0,4811154.0,NULL,NULL,NULL,NULL),
('BH1-69','DU',4458379.0,4157723.0,1385907.67,2171341.0,0,1.44),
('BH1-69','DO',2474565.0,1533633.0,511211.0,513368.0,0,-0.15),
('BH1-69','PR',2193350.0,1703688.0,567896.0,645639.0,0,-7.11),
('BH1-69','OT',230062.0,190996.0,NULL,NULL,NULL,NULL),
('BH1-70','DU',981045.0,1121646.0,373882.0,491891.0,0,4.15),
('BH1-70','DO',466974.0,254695.0,84898.33,100003.0,0,-3.12),
('BH1-70','PR',568695.0,379346.0,126448.67,152849.0,0,-3.6),
('BH1-70','OT',22847.0,2423.0,NULL,NULL,NULL,NULL),
('BH1-71','DU',1020658.0,1077736.0,359245.33,589631.0,0,2.42),
('BH1-71','DO',519977.0,409355.0,136451.67,102626.0,0,9.35),
('BH1-71','PR',335581.0,227448.0,75816.0,81053.0,0,5.56),
('BH1-71','OT',20480.0,9869.0,NULL,NULL,NULL,NULL),
('BH1-72','DU',765207.0,731651.0,243883.67,387147.0,0,-4.29),
('BH1-72','DO',347177.0,180660.0,60220.0,74702.0,0,4.84),
('BH1-72','PR',246539.0,157295.0,52431.67,73143.0,0,-7.33),
('BH1-72','OT',37634.0,17073.0,NULL,NULL,NULL,NULL),
('BH1-73','DU',953432.0,682320.0,227440.0,337699.0,0,2.48),
('BH1-73','DO',681395.0,305917.0,101972.33,124256.0,0,-7.14),
('BH1-73','PR',397662.0,338958.0,112986.0,114695.0,0,-24.68),
('BH1-73','OT',58292.0,59266.0,NULL,NULL,NULL,NULL),
('BH1-74','DU',738037.0,544370.0,181456.67,364973.0,0,5.99),
('BH1-74','DO',459042.0,383006.0,127668.67,111781.0,0,-3.27),
('BH1-74','PR',644873.0,600641.0,200213.67,223899.0,0,3.38),
('BH1-74','OT',90809.0,102365.0,NULL,NULL,NULL,NULL),
('BH1-75','DU',3394375.0,3628542.0,1209514.0,1784906.0,0,6.99),
('BH1-75','DO',1929755.0,1418328.0,472776.0,603688.0,0,0.56),
('BH1-75','PR',849912.0,769007.0,256335.67,406757.0,0,-7.72),
('BH1-75','OT',339975.0,153832.0,NULL,NULL,NULL,NULL),
('BH1-76','DU',1788809.0,1860578.0,620192.67,906711.0,1,5.03),
('BH1-76','DO',816921.0,605876.0,201958.67,273539.0,0,-3.7),
('BH1-76','PR',327638.0,294599.0,98199.67,126285.0,0,-6.34),
('BH1-76','OT',195574.0,38992.0,NULL,NULL,NULL,NULL),
('BH1-77','DU',756886.0,868010.0,289336.67,454004.0,0,15.07),
('BH1-77','DO',556417.0,456311.0,152103.67,203617.0,0,6.25),
('BH1-77','PR',319136.0,257615.0,85871.67,220598.0,0,-6.34),
('BH1-77','OT',87457.0,101679.0,NULL,NULL,NULL,NULL),
('BH1-78','DU',848680.0,899954.0,299984.67,424191.0,0,2.91),
('BH1-78','DO',556417.0,356141.0,118713.67,126532.0,0,2.4),
('BH1-78','PR',203138.0,216793.0,72264.33,59874.0,0,-10.53),
('BH1-78','OT',56944.0,13161.0,NULL,NULL,NULL,NULL),
('BH1-79','DU',5091658.0,4921688.0,1640562.67,2747644.0,0,14.78),
('BH1-79','DO',4165519.0,3341465.0,1113821.67,1183264.0,0,14.86),
('BH1-79','PR',2820886.0,2366052.0,788684.0,900648.0,0,7.17),
('BH1-79','OT',2061551.0,2042447.0,NULL,NULL,NULL,NULL),
('BH1-80','DU',821796.0,521772.0,173924.0,358634.0,0,37.93),
('BH1-80','DO',439269.0,236615.0,78871.67,74658.0,0,58.67),
('BH1-80','PR',511424.0,220132.0,73377.33,78031.0,0,9.62),
('BH1-80','OT',294154.0,195368.0,NULL,NULL,NULL,NULL),
('BH1-81','DU',762269.0,967745.0,322581.67,564391.0,0,30.82),
('BH1-81','DO',905617.0,599472.0,199824.0,276136.0,0,24.62),
('BH1-81','PR',445204.0,449842.0,149947.33,143324.0,0,20.99),
('BH1-81','OT',365192.0,351098.0,NULL,NULL,NULL,NULL),
('BH1-82','DU',772992.0,929973.0,309991.0,530986.0,0,10.65),
('BH1-82','DO',575107.0,596143.0,198714.33,228744.0,0,8.76),
('BH1-82','PR',548226.0,525810.0,175270.0,227827.0,0,-14.0),
('BH1-82','OT',351599.0,525119.0,NULL,NULL,NULL,NULL),
('BH1-83','DU',904670.0,851088.0,283696.0,407962.0,0,4.24),
('BH1-83','DO',761606.0,658792.0,219597.33,244582.0,0,6.01),
('BH1-83','PR',440394.0,392193.0,130731.0,130409.0,1,15.38),
('BH1-83','OT',343658.0,334414.0,NULL,NULL,NULL,NULL),
('BH1-84','DU',923895.0,753218.0,251072.67,495616.0,0,3.0),
('BH1-84','DO',718470.0,518888.0,172962.67,112440.0,0,-6.45),
('BH1-84','PR',592521.0,549125.0,183041.67,235246.0,0,-1.79),
('BH1-84','OT',439247.0,423019.0,NULL,NULL,NULL,NULL),
('BH1-85','DU',906036.0,897892.0,299297.33,390055.0,1,14.81),
('BH1-85','DO',765450.0,731555.0,243851.67,246704.0,0,14.4),
('BH1-85','PR',283117.0,228950.0,76316.67,85811.0,0,9.18),
('BH1-85','OT',267701.0,213429.0,NULL,NULL,NULL,NULL),
('BH1-86','DU',6492482.0,6199118.0,2066372.67,2923065.0,0,-1.33),
('BH1-86','DO',3639634.0,3711644.0,1237214.67,1126579.0,0,0.99),
('BH1-86','PR',3807832.0,3351133.0,1117044.33,1418485.0,0,-11.19),
('BH1-86','OT',2195545.0,2423879.0,NULL,NULL,NULL,NULL),
('BH1-87','DU',936466.0,670010.0,223336.67,361303.0,0,21.32),
('BH1-87','DO',642149.0,664180.0,221393.33,154011.0,0,-3.57),
('BH1-87','PR',513103.0,493386.0,164462.0,144323.0,0,4.7),
('BH1-87','OT',305471.0,232595.0,NULL,NULL,NULL,NULL),
('BH1-88','DU',1231245.0,1311471.0,437157.0,684649.0,0,3.64),
('BH1-88','DO',984987.0,1302210.0,434070.0,432563.0,0,5.26),
('BH1-88','PR',743088.0,532521.0,177507.0,290801.0,0,-2.04),
('BH1-88','OT',741190.0,700838.0,NULL,NULL,NULL,NULL),
('BH1-89','DU',1452394.0,1414621.0,471540.33,616839.0,0,-15.89),
('BH1-89','DO',728202.0,616949.0,205649.67,198929.0,0,0.0),
('BH1-89','PR',1112338.0,1020725.0,340241.67,371966.0,0,-26.01),
('BH1-89','OT',370939.0,391643.0,NULL,NULL,NULL,NULL),
('BH1-90','DU',1341512.0,1080574.0,360191.33,554093.0,0,-5.77),
('BH1-90','DO',756597.0,609786.0,203262.0,161575.0,0,1.43),
('BH1-90','PR',1018821.0,875612.0,291870.67,465740.0,0,-13.97),
('BH1-90','OT',493630.0,809171.0,NULL,NULL,NULL,NULL),
('BH1-91','DU',1530865.0,1722442.0,574147.33,706181.0,1,8.45),
('BH1-91','DO',527699.0,518519.0,172839.67,179501.0,0,0.57),
('BH1-91','PR',420482.0,428889.0,142963.0,145655.0,1,10.94),
('BH1-91','OT',284315.0,289632.0,NULL,NULL,NULL,NULL)
) v(code,slot,tgt,act,prev,fu,golm,golq)
JOIN calc.Employee e ON e.Code=v.code AND e.CompanyId=@MDL;
GO
PRINT '09_seed_mdl_bh1_real.sql applied (91 employees).';
GO
