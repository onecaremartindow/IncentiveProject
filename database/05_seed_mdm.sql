/*====================================================================================
  05_seed_mdm.sql  -  Martin Dow Marker / BU D&C : Performance Bonus Scheme (Qtr 2026)
  ------------------------------------------------------------------------------------
  Source: "MDM Q1/Q2-2026 Incentive scheme" + General T&C pages.
  Engine model: PerformanceBonus ->
      per-product "per-pack by unit band" ladder (WholeQtyAtAchievedSlab, open TOP slab)
      x Achievement% -> Bonus% scale
      + brand value incentives (Azolam, Triphage XR : FixedAmount by value range)
      + Team-C bottom-line reward
      + RM multipliers (1.5x single team / 0.825x two teams, per-pack / #MIEs).
  A representative subset of products is seeded; adding the rest is pure data entry.
====================================================================================*/
USE IncentiveEngine;
SET NOCOUNT ON;
GO

/*----------------------------------------------------------- Company / BU -------*/
-- Seeds assume the tables were just (re)created by 01-03. To reseed, re-run 01-07.
INSERT INTO cfg.Company(Code, Name) VALUES ('MDM', N'Martin Dow Marker (BU D&C)');
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');

INSERT INTO cfg.BusinessUnit(CompanyId, Code, Name) VALUES (@MDM,'D&C', N'Diabetes & Cardio');
DECLARE @DC INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');

/*----------------------------------------------------- Role groups & roles ------*/
INSERT INTO cfg.RoleGroup(CompanyId, Code, Name, IsSupervisor) VALUES
    (@MDM,'MIE', N'MIE / Sr. MIE', 0),
    (@MDM,'RM',  N'Regional Manager', 1);
DECLARE @RG_MIE INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='MIE');
DECLARE @RG_RM  INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='RM');

INSERT INTO cfg.Role(CompanyId, RoleGroupId, Code, Name) VALUES
    (@MDM,@RG_MIE,'MIE',   N'Medical Information Executive'),
    (@MDM,@RG_MIE,'SR_MIE',N'Senior MIE'),
    (@MDM,@RG_RM, 'RM',    N'Regional Manager');

/*------------------------------------------------- Brand families & products ----*/
INSERT INTO cfg.BrandFamily(BusinessUnitId, Code, Name, IsFocused) VALUES
    (@DC,'GLUCOXR', N'Glucophage XR', 1),
    (@DC,'SITAPHAGE',N'Sitaphage',    1),
    (@DC,'AZOLAM',  N'Azolam',        0),
    (@DC,'TRIPHAGE',N'Triphage XR',   1);

INSERT INTO cfg.Product(BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand) VALUES
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='GLUCOXR'),'GXR750', N'Glucophage XR 750',1),
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='GLUCOXR'),'GXR500', N'Glucophage XR 500',1),
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='GLUCOXR'),'GXR1000',N'Glucophage XR 1000',1),
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='SITAPHAGE'),'SITA50500',N'Sitaphage Tab 50/500mg 2x7s',1),
 -- Azolam & Triphage carry brand-value incentives (no per-pack ladder of their own).
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='AZOLAM'),'AZOLAM1', N'Azolam Tablets',0),
 (@DC,(SELECT BrandFamilyId FROM cfg.BrandFamily WHERE BusinessUnitId=@DC AND Code='TRIPHAGE'),'TRIPHAGEXR',N'Triphage XR Tablets',1);

/*------------------------------------------------------- Policy & version -------*/
INSERT INTO cfg.Policy(CompanyId, BusinessUnitId, Code, Name, PolicyType, Frequency)
VALUES (@MDM, @DC, 'MDM-PB-2026', N'MDM D&C Performance Bonus Scheme Qtr 2026',
        'PerformanceBonus', 'Quarterly');
DECLARE @Pol INT = (SELECT PolicyId FROM cfg.Policy WHERE Code='MDM-PB-2026');

INSERT INTO cfg.PolicyVersion(PolicyId, VersionNo, EffectiveFrom, EffectiveTo, Status, ApprovedBy, ApprovedAt, Notes)
VALUES (@Pol, 1, '2026-01-01', '2026-06-30', 'Active', N'Sanaullah Mahar (BU Head)', '2026-01-15',
        N'Q1/Q2 2026 BU D&C performance bonus.');
DECLARE @PV INT = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@Pol AND VersionNo=1);

/*----------------------------------------- Achievement% -> Bonus% scale ---------*/
INSERT INTO cfg.AchievementBonusScale(PolicyVersionId, Code, Name, CapBonusPct)
VALUES (@PV,'PB_SCALE', N'D&C Performance Bonus Achievement Scale', 130);
DECLARE @Scale INT = (SELECT ScaleId FROM cfg.AchievementBonusScale WHERE PolicyVersionId=@PV AND Code='PB_SCALE');

INSERT INTO cfg.AchievementBonusPoint(ScaleId, AchievementPct, BonusPct) VALUES
 (@Scale,90,10),(@Scale,91,20),(@Scale,92,30),(@Scale,93,35),(@Scale,94,40),
 (@Scale,95,52),(@Scale,96,61),(@Scale,97,70),(@Scale,98,80),(@Scale,99,90),(@Scale,100,100),
 (@Scale,101,102),(@Scale,102,103),(@Scale,103,104),(@Scale,104,105),(@Scale,105,106),
 (@Scale,106,108),(@Scale,107,110),(@Scale,108,111),(@Scale,109,113),(@Scale,110,114),
 (@Scale,111,115),(@Scale,112,118),(@Scale,113,120),(@Scale,114,122),(@Scale,115,123),
 (@Scale,116,124),(@Scale,117,125),(@Scale,118,126),(@Scale,119,127),(@Scale,120,128),(@Scale,125,130);

/*----------------------------------------- Per-pack components + slab sets -------*/
-- One component per product. The base offer is the MIE offer; RM is derived by multiplier.
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, RoleGroupId, ProductId, AchievementScaleId, SequenceNo)
SELECT @PV, 'PP_'+p.Code, N'Per-pack - '+p.Name, 'PerPackUnitSlab', @RG_MIE, p.ProductId, @Scale, 1
FROM cfg.Product p
WHERE p.BusinessUnitId=@DC
  AND p.Code IN ('GXR750','GXR500','GXR1000','SITA50500');   -- products with a per-pack ladder

INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'PerUnitByUnitBand','WholeQtyAtAchievedSlab','Units','PerPackRate'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.ComponentType='PerPackUnitSlab';

-- Per-pack ladders (From, To, Rate ; open TOP slab carries TopBaseThreshold).
DECLARE @pp TABLE (ProdCode VARCHAR(20), SlabNo INT, Lower DECIMAL(18,4), Upper DECIMAL(18,4) NULL,
                   IsTop BIT, Rate DECIMAL(18,4), TopBase DECIMAL(18,4) NULL, Label NVARCHAR(40));
INSERT INTO @pp VALUES
-- Glucophage XR 750
('GXR750',1,2400,3000,0,4 ,NULL,N'2,400-3,000'),('GXR750',2,3001,4000,0,5 ,NULL,N'3,001-4,000'),
('GXR750',3,4001,5500,0,7 ,NULL,N'4,001-5,500'),('GXR750',4,5501,7000,0,10,NULL,N'5,501-7,000'),
('GXR750',5,7001,9000,0,12,NULL,N'7,001-9,000'),('GXR750',6,9001,NULL,1,17,9000,N'9,001+ (top)'),
-- Glucophage XR 500
('GXR500',1,1300,2000,0,9 ,NULL,N'1,300-2,000'),('GXR500',2,2001,2800,0,10,NULL,N'2,001-2,800'),
('GXR500',3,2801,3600,0,11,NULL,N'2,801-3,600'),('GXR500',4,3601,4500,0,13,NULL,N'3,601-4,500'),
('GXR500',5,4501,5500,0,16,NULL,N'4,501-5,500'),('GXR500',6,5501,6500,0,21,NULL,N'5,501-6,500'),
('GXR500',7,6501,NULL,1,30,6500,N'6,501+ (top)'),
-- Glucophage XR 1000
('GXR1000',1,700,1000,0,12,NULL,N'700-1,000'),('GXR1000',2,1001,1500,0,15,NULL,N'1,001-1,500'),
('GXR1000',3,1501,2200,0,20,NULL,N'1,501-2,200'),('GXR1000',4,2201,3000,0,25,NULL,N'2,201-3,000'),
('GXR1000',5,3001,4000,0,30,NULL,N'3,001-4,000'),('GXR1000',6,4001,NULL,1,35,4000,N'4,001+ (top)'),
-- Sitaphage 50/500
('SITA50500',1,1350,1700,0,16,NULL,N'1,350-1,700'),('SITA50500',2,1701,2100,0,19,NULL,N'1,701-2,100'),
('SITA50500',3,2101,2500,0,30,NULL,N'2,101-2,500'),('SITA50500',4,2501,3000,0,35,NULL,N'2,501-3,000'),
('SITA50500',5,3001,3500,0,40,NULL,N'3,001-3,500'),('SITA50500',6,3501,4000,0,45,NULL,N'3,501-4,000'),
('SITA50500',7,4001,NULL,1,55,4000,N'4,001+ (top)');

INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, TopBaseThreshold, Label)
SELECT ss.SlabSetId, NULL, pp.SlabNo, pp.Lower, pp.Upper, pp.IsTop, pp.Rate, pp.TopBase, pp.Label
FROM @pp pp
JOIN cfg.Product p        ON p.BusinessUnitId=@DC AND p.Code=pp.ProdCode
JOIN cfg.PolicyComponent c ON c.PolicyVersionId=@PV AND c.ProductId=p.ProductId AND c.ComponentType='PerPackUnitSlab'
JOIN cfg.SlabSet ss        ON ss.ComponentId=c.ComponentId;

/*--------------------------------- Brand value incentives (Azolam, Triphage) ----*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, BrandFamilyId, SequenceNo, ParamsJson)
SELECT @PV,'BRAND_AZOLAM', N'Brand incentive - Azolam', 'BrandValueFixed', bf.BrandFamilyId, 2, NULL
FROM cfg.BrandFamily bf WHERE bf.BusinessUnitId=@DC AND bf.Code='AZOLAM';
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, BrandFamilyId, SequenceNo, ParamsJson)
SELECT @PV,'BRAND_TRIPHAGE', N'Brand incentive - Triphage XR', 'BrandValueFixed', bf.BrandFamilyId, 2,
       N'{"minBrandValue":64000}'
FROM cfg.BrandFamily bf WHERE bf.BusinessUnitId=@DC AND bf.Code='TRIPHAGE';

INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'FixedAmountByValueRange','LookupFixedAmount','BrandValueAchievementPct','Amount'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.ComponentType='BrandValueFixed';

-- Azolam value-range slabs
INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, Label)
SELECT ss.SlabSetId, NULL, v.SlabNo, v.Lower, v.Upper, 0, v.Amount, v.Label
FROM (VALUES
     (1,100.0,104.9999,5000 ,N'100%-104%'),
     (2,105.0,109.9999,6000 ,N'105%-109%'),
     (3,110.0,110.9999,10000,N'110%'),
     (4,111.0,NULL,    15000,N'>110%')
   ) v(SlabNo,Lower,Upper,Amount,Label)
CROSS APPLY (SELECT ss.SlabSetId FROM cfg.SlabSet ss
             JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId
             WHERE c.PolicyVersionId=@PV AND c.Code='BRAND_AZOLAM') ss;

-- Triphage XR value-range slabs
INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, Label)
SELECT ss.SlabSetId, NULL, v.SlabNo, v.Lower, v.Upper, 0, v.Amount, v.Label
FROM (VALUES
     (1,95.0,100.9999,7000 ,N'95%-100%'),
     (2,101.0,104.9999,15000,N'101%-104%'),
     (3,105.0,NULL,    20000,N'105%+')
   ) v(SlabNo,Lower,Upper,Amount,Label)
CROSS APPLY (SELECT ss.SlabSetId FROM cfg.SlabSet ss
             JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId
             WHERE c.PolicyVersionId=@PV AND c.Code='BRAND_TRIPHAGE') ss;

/*------------------------------------------------ Team-C bottom-line reward ------*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, SequenceNo)
VALUES (@PV,'BOTTOMLINE_C', N'Team-C Bottom Line Achievement Reward', 'BottomLineReward', 3);
INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'FixedAmountByValueRange','LookupFixedAmount','PortfolioAchievementPct','Amount'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.Code='BOTTOMLINE_C';
INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, Label)
SELECT ss.SlabSetId, NULL, v.SlabNo, v.Lower, v.Upper, 0, v.Amount, v.Label
FROM (VALUES (1,95.0,99.9999,20000,N'>=95%'),(2,100.0,NULL,40000,N'>=100%')) v(SlabNo,Lower,Upper,Amount,Label)
CROSS APPLY (SELECT ss.SlabSetId FROM cfg.SlabSet ss
             JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId
             WHERE c.PolicyVersionId=@PV AND c.Code='BOTTOMLINE_C') ss;

/*--------------------------------------------------------- Business rules --------*/
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description) VALUES
 (@PV, NULL, 'Eligibility',     'Portfolio','PortfolioValueAchPct','>=',90,'GateContinue',1,
     N'Bottom-line portfolio value achievement must be >= 90% to earn any product incentive.'),
 (@PV, NULL, 'Eligibility',     'Brand',    'BrandValueAchPct',    '>=',90,'GateContinue',2,
     N'Respective brand achievement must be >= 90% to earn that brand/product incentive.'),
 (@PV, NULL, 'GrowthGate',      'Brand',    'UnitGrowthOverPrevQtr','>',0,'GateContinue',3,
     N'Team B/C: unit-wise sales must show positive growth over last quarter.'),
 (@PV, NULL, 'Disqualification','Employee', 'LeftDuringQuarter',   '=', 1,'DisqualifyAll',4,
     N'Leaves organisation before completing the quarter -> not eligible.');

-- Triphage minimum brand value gate.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description)
SELECT @PV, c.ComponentId, 'Eligibility','Brand','BrandValue','>=',64000,'GateContinue',1,
       N'Minimum achievement value of Triphage must be >= 64K to earn any slab.'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.Code='BRAND_TRIPHAGE';

/*----------------------------------------------------- RM multipliers -----------*/
INSERT INTO cfg.Multiplier(PolicyVersionId, Code, Name, AppliesToRoleGroupId, Condition, Factor, DivideByReportingCount, ComponentTypeFilter) VALUES
 (@PV,'RM_ONE_TEAM', N'RM single team = 1.5x MIE offer',   @RG_RM, 'ManagesOneTeam', 1.5000, 1, 'PerPackUnitSlab'),
 (@PV,'RM_TWO_TEAM', N'RM two teams = 0.825x MIE offer',    @RG_RM, 'ManagesTwoTeams',0.8250, 1, 'PerPackUnitSlab');

/*------------------------------------------------------------- Period ------------*/
INSERT INTO cfg.Period(CompanyId, PeriodType, Code, Name, StartDate, EndDate)
VALUES (@MDM,'Quarter','Q2-2026', N'Quarter 2 2026','2026-04-01','2026-06-30');

/*------------------------------------------------------------ Employees ----------*/
DECLARE @role_MIE INT = (SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDM AND Code='MIE');
DECLARE @role_RM  INT = (SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDM AND Code='RM');

INSERT INTO calc.Employee(CompanyId, Code, Name, RoleId, PrimaryBusinessUnitId, ManagesTwoTeams, ReportingMieCount, JoinDate) VALUES
 (@MDM,'MDM-MIE-001', N'Hamza Raza (MIE, D&C)',         @role_MIE,@DC,0,NULL,'2024-02-01'),
 (@MDM,'MDM-RM-001',  N'Nadia Iqbal (RM, 2 teams, 4 MIEs)',@role_RM,@DC,1,4,'2022-07-01');

PRINT '05_seed_mdm.sql applied  (MDM D&C performance bonus seeded).';
GO
