/*====================================================================================
  04_seed_mdl.sql  -  Martin Dow Limited (MDL) : Quarterly Incentive Policy 2026
  ------------------------------------------------------------------------------------
  Source: "MDL Quarterly Incentive Policy - BH1 & BH2 - 2026".
  Engine model: QuarterlyValue -> FixedAmount-by-achievement-band, keyed by
                (RoleGroup, FocusedBrandTier = ALL_THREE/TWO/ONE, PortfolioAch band).
  Also seeds the qualitative (UCC 15% GOLQ) component and the eligibility /
  observation / disqualification rules.
====================================================================================*/
USE IncentiveEngine;
SET NOCOUNT ON;
GO

/*----------------------------------------------------------- Company / BU -------*/
-- Seeds assume the tables were just (re)created by 01-03. To reseed, re-run 01-07.
INSERT INTO cfg.Company(Code, Name) VALUES ('MDL', N'Martin Dow Limited');
DECLARE @MDL INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDL');

INSERT INTO cfg.BusinessUnit(CompanyId, Code, Name) VALUES
    (@MDL, 'BH-1', N'Brave Heart 1'),
    (@MDL, 'BH-2', N'Brave Heart 2');
DECLARE @BH1 INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='BH-1');
DECLARE @BH2 INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDL AND Code='BH-2');

/*----------------------------------------------------- Role groups & roles ------*/
INSERT INTO cfg.RoleGroup(CompanyId, Code, Name, IsSupervisor) VALUES
    (@MDL, 'TM',     N'TM / STM / AFM', 0),
    (@MDL, 'FM',     N'FM / SFM',       1),
    (@MDL, 'SM_HOS', N'SM / SSM & HOS', 1);
DECLARE @RG_TM INT  = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='TM');
DECLARE @RG_FM INT  = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='FM');
DECLARE @RG_SM INT  = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDL AND Code='SM_HOS');

INSERT INTO cfg.Role(CompanyId, RoleGroupId, Code, Name) VALUES
    (@MDL,@RG_TM,'TM', N'Territory Manager'),
    (@MDL,@RG_TM,'STM',N'Senior Territory Manager'),
    (@MDL,@RG_TM,'AFM',N'Area Field Manager'),
    (@MDL,@RG_FM,'FM', N'Field Manager'),
    (@MDL,@RG_FM,'SFM',N'Senior Field Manager'),
    (@MDL,@RG_SM,'SM', N'Sales Manager'),
    (@MDL,@RG_SM,'SSM',N'Senior Sales Manager'),
    (@MDL,@RG_SM,'HOS',N'Head of Sales');

/*------------------------------------------- Focused brand families & products --*/
-- BH-1 focused: Duvel Plus range, Dowtor, Prelin 50/100.   Plus non-focused portfolio.
INSERT INTO cfg.BrandFamily(BusinessUnitId, Code, Name, IsFocused) VALUES
    (@BH1,'DUVEL',  N'Duvel Plus & Duvel Plus XR Range', 1),
    (@BH1,'DOWTOR', N'Dowtor',                           1),
    (@BH1,'PRELIN_L',N'Prelin 50mg & 100mg',             1),
    (@BH2,'EMPATOR',N'Empator & Empator-M range',        1),
    (@BH2,'ROSWIN', N'Roswin',                           1),
    (@BH2,'PRELIN_H',N'Prelin 75mg & 150mg',             1);

-- One representative SKU per focused family + two non-focused portfolio SKUs per BU.
INSERT INTO cfg.Product(BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand)
SELECT bf.BusinessUnitId, bf.BrandFamilyId, bf.Code + '-SKU', bf.Name, 1
FROM cfg.BrandFamily bf
WHERE bf.BusinessUnitId IN (@BH1,@BH2) AND bf.IsFocused = 1;

INSERT INTO cfg.Product(BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand, IsNewLaunch) VALUES
    (@BH1, NULL, 'BH1-PORT1', N'BH-1 Portfolio Product 1', 0, 0),
    (@BH1, NULL, 'BH1-PORT2', N'BH-1 Portfolio Product 2', 0, 0),
    (@BH1, NULL, 'BH1-NEW1',  N'BH-1 New Launch (excluded)',0, 1),
    (@BH2, NULL, 'BH2-PORT1', N'BH-2 Portfolio Product 1', 0, 0),
    (@BH2, NULL, 'BH2-PORT2', N'BH-2 Portfolio Product 2', 0, 0);

/*------------------------------------------------------- Policy & version -------*/
INSERT INTO cfg.Policy(CompanyId, BusinessUnitId, Code, Name, PolicyType, Frequency)
VALUES (@MDL, NULL, 'MDL-QTR-2026', N'MDL Quarterly Incentive Policy 2026 (BH-1 & BH-2)',
        'QuarterlyValue', 'Quarterly');
DECLARE @Pol INT = (SELECT PolicyId FROM cfg.Policy WHERE Code='MDL-QTR-2026');

INSERT INTO cfg.PolicyVersion(PolicyId, VersionNo, EffectiveFrom, EffectiveTo, Status, ApprovedBy, ApprovedAt, Notes)
VALUES (@Pol, 1, '2026-01-01', '2026-12-31', 'Active', N'Asim Mustafa (COO)', '2026-02-03',
        N'Approved via email 03-Feb-2026.');
DECLARE @PV INT = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@Pol AND VersionNo=1);

/*------------------------------------------------ Components (per role group) ---*/
-- Quantitative components (one per role group). ParamsJson carries the brand tier
-- threshold so the engine stays configuration-driven.
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, RoleGroupId, SequenceNo, ParamsJson) VALUES
 (@PV,'QUANT_TM', N'Quantitative - TM/STM/AFM', 'FixedAmountValueSlab', @RG_TM, 1, N'{"brandMetric":"Value","brandThreshold":95}'),
 (@PV,'QUANT_FM', N'Quantitative - FM/SFM',     'FixedAmountValueSlab', @RG_FM, 1, N'{"brandMetric":"Value","brandThreshold":95}'),
 (@PV,'QUANT_SM', N'Quantitative - SM/SSM & HOS','FixedAmountValueSlab',@RG_SM, 1, N'{"brandMetric":"Value","brandThreshold":95}'),
 (@PV,'QUAL_TM',  N'Qualitative UCC - TM/STM/AFM','QualitativeUCC',     @RG_TM, 2, N'{"brandMetric":"Golq","brandThreshold":15}'),
 (@PV,'QUAL_FM',  N'Qualitative UCC - FM/SFM',   'QualitativeUCC',      @RG_FM, 2, N'{"brandMetric":"Golq","brandThreshold":15}'),
 (@PV,'QUAL_SM',  N'Qualitative UCC - SM/SSM & HOS','QualitativeUCC',   @RG_SM, 2, N'{"brandMetric":"Golq","brandThreshold":15}');

/*------------------------------------------------------------ Slab sets ---------*/
INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'FixedAmountByAchievementBand','LookupFixedAmount','PortfolioAchievementPct','Amount'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV;

/*------------------------------------------------------------- Slabs ------------*/
-- Portfolio achievement bands (shared).
DECLARE @band TABLE (BandNo INT, Lower DECIMAL(18,4), Upper DECIMAL(18,4) NULL, Label NVARCHAR(30));
INSERT INTO @band VALUES
    (1, 95.0000, 99.9999, N'95%-99%'),
    (2,100.0000,100.9999, N'100%'),
    (3,101.0000,105.9999, N'101%-105%'),
    (4,106.0000, NULL,    N'106% & Above');

-- Amount matrix: Component code, RoleGroup code, Tier, BandNo, Amount.
DECLARE @amt TABLE (CompCode VARCHAR(10), Tier VARCHAR(20), BandNo INT, Amount DECIMAL(18,2));
INSERT INTO @amt VALUES
-- ===== QUANTITATIVE =====
-- TM/STM/AFM
('QUANT_TM','ALL_THREE',1,50000),('QUANT_TM','ALL_THREE',2,75000),('QUANT_TM','ALL_THREE',3,100000),('QUANT_TM','ALL_THREE',4,150000),
('QUANT_TM','TWO',1,25000),('QUANT_TM','TWO',2,37500),('QUANT_TM','TWO',3,50000),('QUANT_TM','TWO',4,75000),
('QUANT_TM','ONE',1,15000),('QUANT_TM','ONE',2,22500),('QUANT_TM','ONE',3,30000),('QUANT_TM','ONE',4,45000),
-- FM/SFM
('QUANT_FM','ALL_THREE',1,40000),('QUANT_FM','ALL_THREE',2,100000),('QUANT_FM','ALL_THREE',3,125000),('QUANT_FM','ALL_THREE',4,150000),
('QUANT_FM','TWO',1,20000),('QUANT_FM','TWO',2,50000),('QUANT_FM','TWO',3,62500),('QUANT_FM','TWO',4,75000),
('QUANT_FM','ONE',1,12000),('QUANT_FM','ONE',2,30000),('QUANT_FM','ONE',3,37500),('QUANT_FM','ONE',4,45000),
-- SM/SSM & HOS
('QUANT_SM','ALL_THREE',1,30000),('QUANT_SM','ALL_THREE',2,125000),('QUANT_SM','ALL_THREE',3,150000),('QUANT_SM','ALL_THREE',4,175000),
('QUANT_SM','TWO',1,15000),('QUANT_SM','TWO',2,62500),('QUANT_SM','TWO',3,75000),('QUANT_SM','TWO',4,87500),
('QUANT_SM','ONE',1,9000),('QUANT_SM','ONE',2,37500),('QUANT_SM','ONE',3,45000),('QUANT_SM','ONE',4,52500),
-- ===== QUALITATIVE (UCC 15% GOLQ) =====
-- TM/STM/AFM
('QUAL_TM','ALL_THREE',1,15000),('QUAL_TM','ALL_THREE',2,25000),('QUAL_TM','ALL_THREE',3,35000),('QUAL_TM','ALL_THREE',4,50000),
('QUAL_TM','TWO',1,7500),('QUAL_TM','TWO',2,12500),('QUAL_TM','TWO',3,17500),('QUAL_TM','TWO',4,25000),
('QUAL_TM','ONE',1,4500),('QUAL_TM','ONE',2,7500),('QUAL_TM','ONE',3,10500),('QUAL_TM','ONE',4,15000),
-- FM/SFM
('QUAL_FM','ALL_THREE',1,10000),('QUAL_FM','ALL_THREE',2,50000),('QUAL_FM','ALL_THREE',3,75000),('QUAL_FM','ALL_THREE',4,100000),
('QUAL_FM','TWO',1,5000),('QUAL_FM','TWO',2,25000),('QUAL_FM','TWO',3,37500),('QUAL_FM','TWO',4,50000),
('QUAL_FM','ONE',1,3000),('QUAL_FM','ONE',2,15000),('QUAL_FM','ONE',3,22500),('QUAL_FM','ONE',4,30000),
-- SM/SSM & HOS
('QUAL_SM','ALL_THREE',1,5000),('QUAL_SM','ALL_THREE',2,75000),('QUAL_SM','ALL_THREE',3,100000),('QUAL_SM','ALL_THREE',4,125000),
('QUAL_SM','TWO',1,2500),('QUAL_SM','TWO',2,37500),('QUAL_SM','TWO',3,50000),('QUAL_SM','TWO',4,62500),
('QUAL_SM','ONE',1,1500),('QUAL_SM','ONE',2,22500),('QUAL_SM','ONE',3,30000),('QUAL_SM','ONE',4,37500);

INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, Label)
SELECT ss.SlabSetId, a.Tier, b.BandNo, b.Lower, b.Upper,
       0,                       -- fixed-amount bands; IsTopSlab is only for per-pack ladders
       a.Amount, b.Label
FROM @amt a
JOIN cfg.PolicyComponent c ON c.PolicyVersionId=@PV AND c.Code=a.CompCode
JOIN cfg.SlabSet ss        ON ss.ComponentId=c.ComponentId
JOIN @band b               ON b.BandNo=a.BandNo;

/*----------------------------------------- Focused-brand tier qualifier rows ----*/
-- Quantitative tier = count of focused families with >=95% value (per BU; the
-- engine resolves families for the employee's BU). Qualitative tier = >=15% GOLQ.
INSERT INTO cfg.FocusedBrandQualifier(ComponentId, BrandFamilyId, ThresholdMetric, ThresholdValue)
SELECT c.ComponentId, bf.BrandFamilyId,
       CASE WHEN c.ComponentType='QualitativeUCC' THEN 'UccGolqPct' ELSE 'BrandValueAchPct' END,
       CASE WHEN c.ComponentType='QualitativeUCC' THEN 15 ELSE 95 END
FROM cfg.PolicyComponent c
JOIN cfg.BrandFamily bf ON bf.IsFocused=1
                        AND bf.BusinessUnitId IN (@BH1,@BH2)
WHERE c.PolicyVersionId=@PV;

/*--------------------------------------------------------- Business rules --------*/
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description) VALUES
 (@PV, NULL, 'Eligibility',     'Portfolio', 'PortfolioValueAchPct', '>=', 95, 'GateContinue', 1,
     N'95% value achievement of total portfolio (excluding new launch) to earn quantitative.'),
 (@PV, NULL, 'ObservationMonth','FocusedBrand','FollowUpVsPrevQtrAvgPct','>=', 90, 'GateContinue', 2,
     N'Quarter follow-up month sales of each focused brand >= 90% of preceding quarter average monthly sales.'),
 (@PV, NULL, 'Disqualification','Employee',  'LeftDuringQuarter', '=', 1, 'DisqualifyAll', 3,
     N'FF member who leaves the company during the quarter is not entitled.');

-- Qualitative gate: positive UCC GOLM every month during the quarter.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description)
SELECT @PV, c.ComponentId, 'QualitativeGate', 'FocusedBrand', 'UccGolmPositiveAllMonths', '=', 1, 'GateContinue', 1,
       N'Must maintain positive UCC GOLM every month during the quarter to earn qualitative.'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.ComponentType='QualitativeUCC';

/*--------------------------------------------- Supervisor split multiplier -------*/
-- Clause 5: supervisor managing two teams -> value incentive split equally (x0.5).
INSERT INTO cfg.Multiplier(PolicyVersionId, Code, Name, AppliesToRoleGroupId, Condition, Factor, DivideByReportingCount) VALUES
 (@PV,'FM_TWO_TEAMS', N'FM/SFM manages two teams - split',  @RG_FM, 'ManagesTwoTeams', 0.5, 0),
 (@PV,'SM_TWO_TEAMS', N'SM/SSM/HOS manages two teams - split',@RG_SM, 'ManagesTwoTeams', 0.5, 0);

/*------------------------------------------------------------- Period ------------*/
INSERT INTO cfg.Period(CompanyId, PeriodType, Code, Name, StartDate, EndDate, FollowUpMonthStart, FollowUpMonthEnd)
VALUES (@MDL,'Quarter','Q1-2026', N'Quarter 1 2026','2026-01-01','2026-03-31','2026-04-01','2026-04-30');

/*------------------------------------------------------------ Employees ----------*/
DECLARE @role_FM INT = (SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='FM');
DECLARE @role_TM INT = (SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='TM');
DECLARE @role_SM INT = (SELECT RoleId FROM cfg.Role WHERE CompanyId=@MDL AND Code='SM');

INSERT INTO calc.Employee(CompanyId, Code, Name, RoleId, PrimaryBusinessUnitId, ManagesTwoTeams, JoinDate) VALUES
 (@MDL,'MDL-FM-001', N'Ayesha Khan (FM, BH-1)',  @role_FM, @BH1, 0, '2024-05-01'),
 (@MDL,'MDL-TM-001', N'Bilal Ahmed (TM, BH-2)',  @role_TM, @BH2, 0, '2025-01-10'),
 (@MDL,'MDL-SM-002', N'Sana Malik (SM, 2 teams)',@role_SM, @BH1, 1, '2023-03-15');

PRINT '04_seed_mdl.sql applied  (MDL quarterly policy seeded).';
GO
