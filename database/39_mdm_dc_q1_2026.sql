/*====================================================================================
  39_mdm_dc_q1_2026.sql  -  MDM / BU D&C : "Performance Bonus Scheme QTR 1' 2026"
  ------------------------------------------------------------------------------------
  Source of truth : "D&C Q1-2026 Incentive Scheme (1).pdf" (24 pages).
  Scope of THIS script (Part 1 - fully dynamic DATA configuration; no engine code):
     * D&C reference data : all brand families + all ~30 products (idempotent upsert).
     * A NEW policy MDM-DC-2026-Q1-OB (VersionNo 1, created as Draft). The pre-existing
       MDM-PB-2026 policy and all MDL policies are not touched.
     * cfg.Product rows linked to the synced Oracle masters (stg.ProductGroups/Products).
     * Per-pack unit-slab ladders for every per-pack product (pages 1-3, 6-9) exactly
       as printed (From/To units -> PKR per pack, open TOP slab "PKR r x units on top of N").
     * Concor "OFFER ON SLAB" ladders (pages 4-5)  -> ComponentType 'ConcorOfferSlab'
       (lump PKR per unit-band, open TOP band adds per-unit overflow). Handled by engine v2.
     * Discounted-sales ladder (page 11)           -> ComponentType 'DiscountedSalesSlab'.
     * Brand value incentives Azolam / Triphage XR (page 10, with Triphage 64K floor).
     * Team-C bottom-line reward (page 10).
     * Achievement% -> Bonus% scale (header of every page; cap 130).
     * RM multipliers (T&C page 14 : 1.5x single team / 0.825x two teams, / #MIEs per pack).
     * Declarative business rules for the Additional Clauses (page 12) + General T&C
       (page 14) + 85% first-month focus rule (page 13). The clause MECHANICS that need
       new calculation logic (combined-value deduction, GOLQ-ve, per-team growth gate,
       85% first-month, Concor overflow, discounted sales) are implemented in the
       companion engine script 40_mdm_engine_v2.sql; here they are declared as
       cfg.RuleDef / ParamsJson so the policy is self-describing and auditable.

  Idempotent: safe to re-run. Reference data is upserted by Code; the Q1 version subtree
  is dropped and rebuilt each run (no MDM runs reference it). Preserves MDL + MDM v1 data.
====================================================================================*/
USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

/*--------------------------------------------------- Company / BU (ensure) --------*/
IF NOT EXISTS (SELECT 1 FROM cfg.Company WHERE Code='MDM')
    INSERT INTO cfg.Company(Code, Name) VALUES ('MDM', N'Martin Dow Marker (BU D&C)');
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');

IF NOT EXISTS (SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C')
    INSERT INTO cfg.BusinessUnit(CompanyId, Code, Name) VALUES (@MDM,'D&C', N'Diabetes & Cardio');
DECLARE @DC INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');

/*--------------------------------------------------- Role groups & roles (ensure) -*/
IF NOT EXISTS (SELECT 1 FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='MIE')
    INSERT INTO cfg.RoleGroup(CompanyId, Code, Name, IsSupervisor) VALUES (@MDM,'MIE', N'MIE / Sr. MIE', 0);
IF NOT EXISTS (SELECT 1 FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='RM')
    INSERT INTO cfg.RoleGroup(CompanyId, Code, Name, IsSupervisor) VALUES (@MDM,'RM',  N'Regional Manager', 1);
DECLARE @RG_MIE INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='MIE');
DECLARE @RG_RM  INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='RM');

IF NOT EXISTS (SELECT 1 FROM cfg.Role WHERE CompanyId=@MDM AND Code='MIE')
    INSERT INTO cfg.Role(CompanyId, RoleGroupId, Code, Name) VALUES (@MDM,@RG_MIE,'MIE', N'Medical Information Executive');
IF NOT EXISTS (SELECT 1 FROM cfg.Role WHERE CompanyId=@MDM AND Code='SR_MIE')
    INSERT INTO cfg.Role(CompanyId, RoleGroupId, Code, Name) VALUES (@MDM,@RG_MIE,'SR_MIE', N'Senior MIE');
IF NOT EXISTS (SELECT 1 FROM cfg.Role WHERE CompanyId=@MDM AND Code='RM')
    INSERT INTO cfg.Role(CompanyId, RoleGroupId, Code, Name) VALUES (@MDM,@RG_RM,'RM', N'Regional Manager');
GO

/*=====================================================================================
  1) BRAND FAMILIES  (idempotent upsert by Code; IsFocused per page-13 focus list +
     clause 2 Azolam removed from focused list for Q1).
=====================================================================================*/
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @DC  INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');

DECLARE @bf TABLE (Code VARCHAR(40), Name NVARCHAR(150), IsFocused BIT);
INSERT INTO @bf VALUES
 ('GLUCOXR',     N'Glucophage XR',   1),
 ('SITAPHAGE',   N'Sitaphage',       1),
 ('EMPAPHAGEM',  N'Empaphage M',     1),
 ('LODOPIN',     N'Lodopin',         0),   -- plain Lodopin not in page-13 focus list
 ('CRESCOR',     N'Crescor',         1),
 ('LODOPINV',    N'Lodopin V',       1),
 ('CONCOR',      N'Concor',          1),
 ('LODOPINVHCT', N'Lodopin V HCT',   0),   -- NOT in p.13 focus list (team-C growth-gate brand via clause 5 rule only)
 ('SITAPHAGEXR', N'Sitaphage XR',    1),
 ('EMPAPHAGE',   N'Empaphage',       1),
 ('EMPAPHAGEL',  N'Empaphage L',     1),
 ('AZOLAM',      N'Azolam',          0),   -- clause 1/2 : not focused, bottom-line excluded
 ('TRIPHAGE',    N'Triphage XR',     0);   -- NOT in p.13 focus list (team-C growth-gate brand via clause 5 rule only)

MERGE cfg.BrandFamily AS tgt
USING (SELECT @DC AS BU, Code, Name, IsFocused FROM @bf) AS src
   ON tgt.BusinessUnitId = src.BU AND tgt.Code = src.Code
WHEN MATCHED THEN UPDATE SET tgt.Name = src.Name, tgt.IsFocused = src.IsFocused
WHEN NOT MATCHED THEN INSERT (BusinessUnitId, Code, Name, IsFocused)
     VALUES (src.BU, src.Code, src.Name, src.IsFocused);
GO

/*=====================================================================================
  2) PRODUCTS  (idempotent upsert by Code).  IsFocusedBrand inherits brand focus.
=====================================================================================*/
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @DC  INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');

DECLARE @pr TABLE (Code VARCHAR(50), Name NVARCHAR(200), BrandCode VARCHAR(40));
INSERT INTO @pr VALUES
 ('GXR750',        N'Glucophage XR 750',              'GLUCOXR'),
 ('GXR500',        N'Glucophage XR 500',              'GLUCOXR'),
 ('GXR1000',       N'Glucophage XR 1000',             'GLUCOXR'),
 ('SITA50500',     N'Sitaphage Tab 50/500mg 2x7s',    'SITAPHAGE'),
 ('SITA501000',    N'Sitaphage Tab 50/1000mg 2x7s',   'SITAPHAGE'),
 ('EMPM5',         N'Empaphage-M Tab 5mg (All SKUs)', 'EMPAPHAGEM'),
 ('EMPM125',       N'Empaphage-M Tab 12.5mg (All SKUs)','EMPAPHAGEM'),
 ('LODO5',         N'Lodopin 5mg Tablets',            'LODOPIN'),
 ('LODO10',        N'Lodopin 10mg Tablets',           'LODOPIN'),
 ('CRES5',         N'Crescor 5mg',                    'CRESCOR'),
 ('CRES10',        N'Crescor 10mg',                   'CRESCOR'),
 ('CRES20',        N'Crescor 20mg',                   'CRESCOR'),
 ('LODOV580',      N'Lodopin-V 5/80mg Tablets',       'LODOPINV'),
 ('LODOV5160',     N'Lodopin-V 5/160mg Tablets',      'LODOPINV'),
 ('LODOV10160',    N'Lodopin-V 10/160mg Tablet',      'LODOPINV'),
 ('CONC25',        N'Concor 2.5mg Tablets',           'CONCOR'),
 ('CONC5',         N'Concor 5 Tablets',               'CONCOR'),
 ('CONC10',        N'Concor 10 Tablets',              'CONCOR'),
 ('LVHCT516012_5', N'Lodopin V HCT 5/160/12.5',       'LODOPINVHCT'),
 ('LVHCT1016012_5',N'Lodopin V HCT 10/160/12.5',      'LODOPINVHCT'),
 ('LVHCT1016025',  N'Lodopin V HCT 10/160/25',        'LODOPINVHCT'),
 ('SXR50500',      N'Sitaphage XR 50/500mg',          'SITAPHAGEXR'),
 ('SXR501000',     N'Sitaphage XR 50/1000mg',         'SITAPHAGEXR'),
 ('SXR1001000',    N'Sitaphage XR 100/1000mg',        'SITAPHAGEXR'),
 ('EMP10',         N'Empaphage 10mg',                 'EMPAPHAGE'),
 ('EMP25',         N'Empaphage 25mg',                 'EMPAPHAGE'),
 ('EMPL10',        N'Empaphage L 10mg+5mg 2x7s',      'EMPAPHAGEL'),
 ('EMPL25',        N'Empaphage L 25mg+5mg 2x7s',      'EMPAPHAGEL'),
 ('AZOLAM1',       N'Azolam Tablets',                 'AZOLAM'),
 ('TRIPHAGEXR',    N'Triphage XR Tablets',            'TRIPHAGE');

MERGE cfg.Product AS tgt
USING (
    SELECT @DC AS BU, pr.Code, pr.Name, bf.BrandFamilyId, bf.IsFocused
    FROM @pr pr
    JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=@DC AND bf.Code=pr.BrandCode
) AS src
   ON tgt.BusinessUnitId = src.BU AND tgt.Code = src.Code
WHEN MATCHED THEN UPDATE SET tgt.Name=src.Name, tgt.BrandFamilyId=src.BrandFamilyId,
                             tgt.IsFocusedBrand=src.IsFocused, tgt.IsActive=1
WHEN NOT MATCHED THEN INSERT (BusinessUnitId, BrandFamilyId, Code, Name, IsFocusedBrand, IsNewLaunch, IsActive)
     VALUES (src.BU, src.BrandFamilyId, src.Code, src.Name, src.IsFocused, 0, 1);
GO

/*=====================================================================================
  2b) LINK cfg.Product -> synced Oracle masters (stg.ProductGroups / stg.Products, CMPID 01 / BUID 01)
      BY CODE so the scheme uses the existing Reference Data. Single-SKU products get SourcePrdId;
      multi-SKU ("All SKUs") products get SourceGrpId only (SKU lists go in component ParamsJson).
      INST / TENDER SKUs are deliberately NOT mapped (scheme = market sales only).
=====================================================================================*/
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @DC  INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');
DECLARE @map TABLE (Code VARCHAR(50), PrdId NVARCHAR(30) NULL, GrpId NVARCHAR(30));
INSERT INTO @map VALUES
 ('GXR750','120037','1764'),('GXR500','41000334','1764'),('GXR1000','41000336','1764'),
 ('SITA50500','41000304','1878'),('SITA501000','41000306','1878'),
 ('EMPM5',NULL,'1980'),('EMPM125',NULL,'1980'),
 ('LODO5','130320','0230'),('LODO10','130330','0230'),
 ('CRES5','41000284','1767'),('CRES10','41000285','1767'),('CRES20','41000286','1767'),
 ('LODOV580','41000315','1890'),('LODOV5160','41000317','1890'),('LODOV10160','41000319','1890'),
 ('CONC25','150403','0160'),('CONC5','150405','0150'),('CONC10','150395','0150'),
 ('LVHCT516012_5','41000349','1969'),('LVHCT1016012_5','41000351','1969'),('LVHCT1016025','41000353','1969'),
 ('SXR50500','41000402','2007'),('SXR501000','41000404','2007'),('SXR1001000','41000406','2007'),
 ('EMP10','16000023','1934'),('EMP25','16000025','1934'),
 ('EMPL10','16000076','2005'),('EMPL25',NULL,'2005'),
 ('AZOLAM1',NULL,'0131'),('TRIPHAGEXR',NULL,'2051');

UPDATE p SET p.SourcePrdId=m.PrdId, p.SourceGrpId=m.GrpId
FROM cfg.Product p JOIN @map m ON m.Code=p.Code
WHERE p.BusinessUnitId=@DC
  AND EXISTS (SELECT 1 FROM stg.ProductGroups g WHERE g.GRPID=m.GrpId AND g.CMPID='01' AND g.BUID='01')
  AND (m.PrdId IS NULL OR EXISTS (SELECT 1 FROM stg.Products sp WHERE sp.PRDID=m.PrdId AND sp.GRPID=m.GrpId));
PRINT CONCAT('Products mapped to Oracle masters: ', @@ROWCOUNT, ' of 30');
GO

/*=====================================================================================
  3) NEW POLICY MDM-DC-2026-Q1-OB + its Q1-2026 version (VersionNo 1).  Rebuilt each run.
=====================================================================================*/
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @DC  INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@MDM AND Code='D&C');

DECLARE @RG_MIE INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='MIE');
DECLARE @RG_RM  INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@MDM AND Code='RM');

-- A NEW, separate policy. The pre-existing MDM-PB-2026 (4-product seed) is left untouched.
IF NOT EXISTS (SELECT 1 FROM cfg.Policy WHERE CompanyId=@MDM AND Code='MDM-DC-2026-Q1-OB')
    INSERT INTO cfg.Policy(CompanyId, BusinessUnitId, Code, Name, PolicyType, Frequency)
    VALUES (@MDM, @DC, 'MDM-DC-2026-Q1-OB', N'MDM D&C Performance Bonus Scheme Q1-2026', 'PerformanceBonus', 'Quarterly');
DECLARE @Pol INT = (SELECT PolicyId FROM cfg.Policy WHERE CompanyId=@MDM AND Code='MDM-DC-2026-Q1-OB');

-- (Re)create VersionNo 1 of the new policy = the complete Q1-2026 scheme (rebuilt each run).
DECLARE @PV INT = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@Pol AND VersionNo=1);

IF @PV IS NOT NULL
BEGIN
    -- Drop the version-2 subtree (children first) so the rebuild is clean & idempotent.
    DELETE s  FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId=@PV;
    DELETE FROM cfg.SlabSet              WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.FocusedBrandQualifier WHERE ComponentId IN (SELECT ComponentId FROM cfg.PolicyComponent WHERE PolicyVersionId=@PV);
    DELETE FROM cfg.RuleDef              WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.Multiplier           WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.AchievementBonusPoint WHERE ScaleId IN (SELECT ScaleId FROM cfg.AchievementBonusScale WHERE PolicyVersionId=@PV);
    UPDATE cfg.PolicyComponent SET AchievementScaleId=NULL WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.AchievementBonusScale WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.PolicyComponent      WHERE PolicyVersionId=@PV;
    UPDATE cfg.PolicyVersion
       SET EffectiveFrom='2026-01-01', EffectiveTo='2026-03-31', Status='Draft',
           ApprovedBy=NULL, ApprovedAt=NULL,
           Notes=N'Complete Q1-2026 BU D&C Performance Bonus Scheme (per PDF). Draft until validated + approved.'
     WHERE PolicyVersionId=@PV;
END
ELSE
BEGIN
    INSERT INTO cfg.PolicyVersion(PolicyId, VersionNo, EffectiveFrom, EffectiveTo, Status, ApprovedBy, ApprovedAt, Notes)
    VALUES (@Pol, 1, '2026-01-01', '2026-03-31', 'Draft', NULL, NULL,
            N'Complete Q1-2026 BU D&C Performance Bonus Scheme (per PDF). Draft until validated + approved.');
    SET @PV = SCOPE_IDENTITY();
END
PRINT CONCAT('MDM-PB-2026 Q1 PolicyVersionId = ', @PV);

/*--------------------------------------- Achievement% -> Bonus% scale (page header) */
-- No overall cap imposed: the printed scale tops out at 125% ach -> 130% bonus; the T&C "140% PB"
-- wording is captured verbatim in the TopSlabLockPct rule instead of being assumed here.
INSERT INTO cfg.AchievementBonusScale(PolicyVersionId, Code, Name, CapBonusPct)
VALUES (@PV,'PB_SCALE', N'D&C Q1-2026 Achievement -> Bonus Scale', NULL);
DECLARE @Scale INT = (SELECT ScaleId FROM cfg.AchievementBonusScale WHERE PolicyVersionId=@PV AND Code='PB_SCALE');

INSERT INTO cfg.AchievementBonusPoint(ScaleId, AchievementPct, BonusPct) VALUES
 (@Scale,90,10),(@Scale,91,20),(@Scale,92,30),(@Scale,93,35),(@Scale,94,40),
 (@Scale,95,52),(@Scale,96,61),(@Scale,97,70),(@Scale,98,80),(@Scale,99,90),(@Scale,100,100),
 (@Scale,101,102),(@Scale,102,103),(@Scale,103,104),(@Scale,104,105),(@Scale,105,106),
 (@Scale,106,108),(@Scale,107,110),(@Scale,108,111),(@Scale,109,113),(@Scale,110,114),
 (@Scale,111,115),(@Scale,112,118),(@Scale,113,120),(@Scale,114,122),(@Scale,115,123),
 (@Scale,116,124),(@Scale,117,125),(@Scale,118,126),(@Scale,119,127),(@Scale,120,128),(@Scale,125,130);

/*=====================================================================================
  4) PER-PACK COMPONENTS + SLAB LADDERS  (pages 1-3, 6-9)
=====================================================================================*/
-- Per-pack products (NOT Concor, NOT brand-value). One component + slab set each.
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, RoleGroupId, ProductId, AchievementScaleId, SequenceNo)
SELECT @PV, 'PP_'+p.Code, N'Per-pack - '+p.Name, 'PerPackUnitSlab', @RG_MIE, p.ProductId, @Scale, 1
FROM cfg.Product p
WHERE p.BusinessUnitId=@DC
  AND p.Code IN ('GXR750','GXR500','GXR1000','SITA50500','SITA501000','EMPM5','EMPM125',
                 'LODO5','LODO10','CRES5','CRES10','CRES20','LODOV580','LODOV5160','LODOV10160',
                 'LVHCT516012_5','LVHCT1016012_5','LVHCT1016025','SXR50500','SXR501000','SXR1001000',
                 'EMP10','EMP25','EMPL10','EMPL25');

INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'PerUnitByUnitBand','WholeQtyAtAchievedSlab','Units','PerPackRate'
FROM cfg.PolicyComponent c
WHERE c.PolicyVersionId=@PV AND c.ComponentType='PerPackUnitSlab';

-- Ladder rows (ProdCode, SlabNo, Lower, Upper NULL=open, IsTop, Rate, TopBase, Label)
DECLARE @pp TABLE (ProdCode VARCHAR(50), SlabNo INT, Lower DECIMAL(18,4), Upper DECIMAL(18,4) NULL,
                   IsTop BIT, Rate DECIMAL(18,4), TopBase DECIMAL(18,4) NULL, Label NVARCHAR(60));
INSERT INTO @pp VALUES
-- GLUCOPHAGE XR 750 (p1)
('GXR750',1,2400,3000,0,4,NULL,N'2,400-3,000'),('GXR750',2,3001,4000,0,5,NULL,N'3,001-4,000'),
('GXR750',3,4001,5500,0,7,NULL,N'4,001-5,500'),('GXR750',4,5501,7000,0,10,NULL,N'5,501-7,000'),
('GXR750',5,7001,9000,0,12,NULL,N'7,001-9,000'),('GXR750',6,9001,NULL,1,17,9000,N'9,001+ (top)'),
-- GLUCOPHAGE XR 500 (p1)
('GXR500',1,1300,2000,0,9,NULL,N'1,300-2,000'),('GXR500',2,2001,2800,0,10,NULL,N'2,001-2,800'),
('GXR500',3,2801,3600,0,11,NULL,N'2,801-3,600'),('GXR500',4,3601,4500,0,13,NULL,N'3,601-4,500'),
('GXR500',5,4501,5500,0,16,NULL,N'4,501-5,500'),('GXR500',6,5501,6500,0,21,NULL,N'5,501-6,500'),
('GXR500',7,6501,NULL,1,30,6500,N'6,501+ (top)'),
-- GLUCOPHAGE XR 1000 (p1)
('GXR1000',1,700,1000,0,12,NULL,N'700-1,000'),('GXR1000',2,1001,1500,0,15,NULL,N'1,001-1,500'),
('GXR1000',3,1501,2200,0,20,NULL,N'1,501-2,200'),('GXR1000',4,2201,3000,0,25,NULL,N'2,201-3,000'),
('GXR1000',5,3001,4000,0,30,NULL,N'3,001-4,000'),('GXR1000',6,4001,NULL,1,35,4000,N'4,001+ (top)'),
-- Sitaphage 50/500 2x7 (p1)
('SITA50500',1,1350,1700,0,16,NULL,N'1,350-1,700'),('SITA50500',2,1701,2100,0,19,NULL,N'1,701-2,100'),
('SITA50500',3,2101,2500,0,30,NULL,N'2,101-2,500'),('SITA50500',4,2501,3000,0,35,NULL,N'2,501-3,000'),
('SITA50500',5,3001,3500,0,40,NULL,N'3,001-3,500'),('SITA50500',6,3501,4000,0,45,NULL,N'3,501-4,000'),
('SITA50500',7,4001,NULL,1,55,4000,N'4,001+ (top)'),
-- Sitaphage 50/1000 2x7 (p2)
('SITA501000',1,400,600,0,20,NULL,N'400-600'),('SITA501000',2,601,800,0,23,NULL,N'601-800'),
('SITA501000',3,801,1100,0,27,NULL,N'801-1,100'),('SITA501000',4,1101,1400,0,40,NULL,N'1,101-1,400'),
('SITA501000',5,1401,1800,0,45,NULL,N'1,401-1,800'),('SITA501000',6,1801,NULL,1,55,1800,N'1,801+ (top)'),
-- Empaphage-M 5mg (p2)
('EMPM5',1,450,550,0,30,NULL,N'450-550'),('EMPM5',2,551,700,0,35,NULL,N'551-700'),
('EMPM5',3,701,900,0,40,NULL,N'701-900'),('EMPM5',4,901,1100,0,45,NULL,N'901-1,100'),
('EMPM5',5,1101,1300,0,50,NULL,N'1,101-1,300'),('EMPM5',6,1301,1500,0,55,NULL,N'1,301-1,500'),
('EMPM5',7,1501,1700,0,60,NULL,N'1,501-1,700'),('EMPM5',8,1701,NULL,1,65,1700,N'1,701+ (top)'),
-- Empaphage-M 12.5mg (p2)
('EMPM125',1,700,800,0,35,NULL,N'700-800'),('EMPM125',2,801,1000,0,45,NULL,N'801-1,000'),
('EMPM125',3,1001,1200,0,50,NULL,N'1,001-1,200'),('EMPM125',4,1201,1400,0,55,NULL,N'1,201-1,400'),
('EMPM125',5,1401,1600,0,60,NULL,N'1,401-1,600'),('EMPM125',6,1601,1800,0,65,NULL,N'1,601-1,800'),
('EMPM125',7,1801,2000,0,70,NULL,N'1,801-2,000'),('EMPM125',8,2001,NULL,1,80,2000,N'2,001+ (top)'),
-- Lodopin 5mg (p3)
('LODO5',1,2200,3300,0,4,NULL,N'2,200-3,300'),('LODO5',2,3301,5500,0,5,NULL,N'3,301-5,500'),
('LODO5',3,5501,7500,0,8,NULL,N'5,501-7,500'),('LODO5',4,7501,11000,0,9,NULL,N'7,501-11,000'),
('LODO5',5,11001,NULL,1,10,11000,N'11,001+ (top)'),
-- Lodopin 10mg (p3)
('LODO10',1,800,1200,0,3,NULL,N'800-1,200'),('LODO10',2,1201,2400,0,4,NULL,N'1,201-2,400'),
('LODO10',3,2410,3800,0,7,NULL,N'2,410-3,800'),('LODO10',4,3801,6000,0,8,NULL,N'3,801-6,000'),
('LODO10',5,6001,NULL,1,9,6000,N'6,001+ (top)'),
-- Crescor 5mg (p3)
('CRES5',1,150,220,0,15,NULL,N'150-220'),('CRES5',2,221,300,0,30,NULL,N'221-300'),
('CRES5',3,301,400,0,35,NULL,N'301-400'),('CRES5',4,401,500,0,37,NULL,N'401-500'),
('CRES5',5,501,1000,0,40,NULL,N'501-1,000'),('CRES5',6,1001,NULL,1,50,1000,N'1,001+ (top)'),
-- Crescor 10mg (p3)
('CRES10',1,600,900,0,25,NULL,N'600-900'),('CRES10',2,901,1200,0,30,NULL,N'901-1,200'),
('CRES10',3,1201,1450,0,45,NULL,N'1,201-1,450'),('CRES10',4,1451,1700,0,60,NULL,N'1,451-1,700'),
('CRES10',5,1701,2000,0,70,NULL,N'1,701-2,000'),('CRES10',6,2001,2500,0,80,NULL,N'2,001-2,500'),
('CRES10',7,2501,NULL,1,90,2500,N'2,501+ (top)'),
-- Crescor 20mg (p3)
('CRES20',1,150,350,0,25,NULL,N'150-350'),('CRES20',2,351,450,0,40,NULL,N'351-450'),
('CRES20',3,451,650,0,60,NULL,N'451-650'),('CRES20',4,651,850,0,70,NULL,N'651-850'),
('CRES20',5,851,1300,0,80,NULL,N'851-1,300'),('CRES20',6,1301,NULL,1,90,1300,N'1,301+ (top)'),
-- Lodopin-V 5/80 (p4)
('LODOV580',1,1500,1700,0,25,NULL,N'1,500-1,700'),('LODOV580',2,1701,2000,0,30,NULL,N'1,701-2,000'),
('LODOV580',3,2001,2300,0,35,NULL,N'2,001-2,300'),('LODOV580',4,2301,2600,0,40,NULL,N'2,301-2,600'),
('LODOV580',5,2601,3000,0,45,NULL,N'2,601-3,000'),('LODOV580',6,3001,3400,0,50,NULL,N'3,001-3,400'),
('LODOV580',7,3401,3800,0,55,NULL,N'3,401-3,800'),('LODOV580',8,3801,4200,0,60,NULL,N'3,801-4,200'),
('LODOV580',9,4201,NULL,1,70,4200,N'4,201+ (top)'),
-- Lodopin-V 5/160 (p4)
('LODOV5160',1,350,450,0,25,NULL,N'350-450'),('LODOV5160',2,451,600,0,30,NULL,N'451-600'),
('LODOV5160',3,601,750,0,35,NULL,N'601-750'),('LODOV5160',4,751,900,0,45,NULL,N'751-900'),
('LODOV5160',5,901,1050,0,50,NULL,N'901-1,050'),('LODOV5160',6,1051,1300,0,52,NULL,N'1,051-1,300'),
('LODOV5160',7,1301,1600,0,55,NULL,N'1,301-1,600'),('LODOV5160',8,1601,NULL,1,60,1600,N'1,601+ (top)'),
-- Lodopin-V 10/160 (p4)
('LODOV10160',1,300,400,0,22,NULL,N'300-400'),('LODOV10160',2,401,500,0,27,NULL,N'401-500'),
('LODOV10160',3,501,600,0,32,NULL,N'501-600'),('LODOV10160',4,601,700,0,38,NULL,N'601-700'),
('LODOV10160',5,701,800,0,42,NULL,N'701-800'),('LODOV10160',6,801,1000,0,45,NULL,N'801-1,000'),
('LODOV10160',7,1001,1500,0,50,NULL,N'1,001-1,500'),('LODOV10160',8,1501,NULL,1,55,1500,N'1,501+ (top)'),
-- Lodopin V HCT 5/160/12.5 (p6)
('LVHCT516012_5',1,320,400,0,18,NULL,N'320-400'),('LVHCT516012_5',2,401,600,0,24,NULL,N'401-600'),
('LVHCT516012_5',3,601,750,0,28,NULL,N'601-750'),('LVHCT516012_5',4,751,900,0,32,NULL,N'751-900'),
('LVHCT516012_5',5,901,1100,0,36,NULL,N'901-1,100'),('LVHCT516012_5',6,1101,1300,0,40,NULL,N'1,101-1,300'),
('LVHCT516012_5',7,1301,NULL,1,45,1300,N'1,301+ (top)'),
-- Lodopin V HCT 10/160/12.5 (p6)
('LVHCT1016012_5',1,220,350,0,19,NULL,N'220-350'),('LVHCT1016012_5',2,351,450,0,25,NULL,N'351-450'),
('LVHCT1016012_5',3,451,550,0,30,NULL,N'451-550'),('LVHCT1016012_5',4,551,650,0,35,NULL,N'551-650'),
('LVHCT1016012_5',5,651,800,0,40,NULL,N'651-800'),('LVHCT1016012_5',6,801,1000,0,45,NULL,N'801-1,000'),
('LVHCT1016012_5',7,1001,NULL,1,50,1000,N'1,001+ (top)'),
-- Lodopin V HCT 10/160/25 (p6)
('LVHCT1016025',1,90,125,0,30,NULL,N'90-125'),('LVHCT1016025',2,126,175,0,30,NULL,N'126-175'),
('LVHCT1016025',3,176,225,0,40,NULL,N'176-225'),('LVHCT1016025',4,226,300,0,50,NULL,N'226-300'),
('LVHCT1016025',5,301,NULL,1,60,300,N'301+ (top)'),
-- Sitaphage XR 50/500 (p7)
('SXR50500',1,150,200,0,25,NULL,N'150-200'),('SXR50500',2,201,270,0,35,NULL,N'201-270'),
('SXR50500',3,271,500,0,50,NULL,N'271-500'),('SXR50500',4,501,1000,0,75,NULL,N'501-1,000'),
('SXR50500',5,1001,NULL,1,80,1000,N'1,001+ (top)'),
-- Sitaphage XR 50/1000 (p7)
('SXR501000',1,50,100,0,25,NULL,N'50-100'),('SXR501000',2,101,150,0,45,NULL,N'101-150'),
('SXR501000',3,151,250,0,55,NULL,N'151-250'),('SXR501000',4,251,600,0,75,NULL,N'251-600'),
('SXR501000',5,601,NULL,1,80,600,N'601+ (top)'),
-- Sitaphage XR 100/1000 (p7)
('SXR1001000',1,40,70,0,40,NULL,N'40-70'),('SXR1001000',2,71,110,0,50,NULL,N'71-110'),
('SXR1001000',3,111,150,0,60,NULL,N'111-150'),('SXR1001000',4,151,300,0,70,NULL,N'151-300'),
('SXR1001000',5,301,NULL,1,85,300,N'301+ (top)'),
-- Empaphage 10mg (p8)
('EMP10',1,450,600,0,25,NULL,N'450-600'),('EMP10',2,601,850,0,35,NULL,N'601-850'),
('EMP10',3,851,1050,0,55,NULL,N'851-1,050'),('EMP10',4,1051,1300,0,65,NULL,N'1,051-1,300'),
('EMP10',5,1301,1450,0,75,NULL,N'1,301-1,450'),('EMP10',6,1451,1600,0,80,NULL,N'1,451-1,600'),
('EMP10',7,1601,1900,0,85,NULL,N'1,601-1,900'),('EMP10',8,1901,NULL,1,90,1900,N'1,901+ (top)'),
-- Empaphage 25mg (p8)
('EMP25',1,150,200,0,30,NULL,N'150-200'),('EMP25',2,201,280,0,40,NULL,N'201-280'),
('EMP25',3,281,330,0,60,NULL,N'281-330'),('EMP25',4,331,400,0,70,NULL,N'331-400'),
('EMP25',5,401,500,0,75,NULL,N'401-500'),('EMP25',6,501,700,0,80,NULL,N'501-700'),
('EMP25',7,701,850,0,90,NULL,N'701-850'),('EMP25',8,851,NULL,1,95,850,N'851+ (top)'),
-- Empaphage L 25mg+5mg 2x7 (p9)
('EMPL25',1,250,450,0,22,NULL,N'250-450'),('EMPL25',2,451,600,0,27,NULL,N'451-600'),
('EMPL25',3,601,750,0,35,NULL,N'601-750'),('EMPL25',4,751,950,0,45,NULL,N'751-950'),
('EMPL25',5,951,1150,0,65,NULL,N'951-1,150'),('EMPL25',6,1151,1350,0,75,NULL,N'1,151-1,350'),
('EMPL25',7,1351,NULL,1,85,1350,N'1,351+ (top)'),
-- Empaphage L 10mg+5mg 2x7 (p9)
('EMPL10',1,350,550,0,22,NULL,N'350-550'),('EMPL10',2,551,750,0,28,NULL,N'551-750'),
('EMPL10',3,751,950,0,32,NULL,N'751-950'),('EMPL10',4,951,1200,0,50,NULL,N'951-1,200'),
('EMPL10',5,1201,1500,0,55,NULL,N'1,201-1,500'),('EMPL10',6,1501,1800,0,65,NULL,N'1,501-1,800'),
('EMPL10',7,1801,NULL,1,80,1800,N'1,801+ (top)');

INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, TopBaseThreshold, Label)
SELECT ss.SlabSetId, NULL, pp.SlabNo, pp.Lower, pp.Upper, pp.IsTop, pp.Rate, pp.TopBase, pp.Label
FROM @pp pp
JOIN cfg.Product p         ON p.BusinessUnitId=@DC AND p.Code=pp.ProdCode
JOIN cfg.PolicyComponent c ON c.PolicyVersionId=@PV AND c.ProductId=p.ProductId AND c.ComponentType='PerPackUnitSlab'
JOIN cfg.SlabSet ss        ON ss.ComponentId=c.ComponentId;

-- Multi-SKU products: record the exact Oracle PRDIDs that roll up into the product (market SKUs only).
UPDATE c SET c.ParamsJson = v.j
FROM cfg.PolicyComponent c
JOIN cfg.Product p ON p.ProductId=c.ProductId
JOIN (VALUES
  ('EMPM5',  N'{"sourceGrpId":"1980","sourcePrdIds":["41000376","41000378","41000380"]}'),
  ('EMPM125',N'{"sourceGrpId":"1980","sourcePrdIds":["41000382","41000384","41000386"]}'),
  ('EMPL25', N'{"sourceGrpId":"2005","sourcePrdIds":["41000519","16000078"]}')
) v(Code,j) ON v.Code=p.Code
WHERE c.PolicyVersionId=@PV AND c.ComponentType='PerPackUnitSlab';

/*=====================================================================================
  5) CONCOR "OFFER ON SLAB" COMPONENTS (pages 4-5)
     Lump PKR by unit band; open TOP band adds per-unit overflow (Concor 5 & 10).
     Engine v2 computes via calc.fn_LumpByUnitBand (base lump of band below top +
     (units - TopBaseThreshold) * top OutputValue).  Concor 2.5 has no overflow:
     its last band is a normal open band (IsTop=0) returning the flat lump.
=====================================================================================*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, RoleGroupId, ProductId, AchievementScaleId, SequenceNo)
SELECT @PV, 'CO_'+p.Code, N'Offer-on-slab - '+p.Name, 'ConcorOfferSlab', @RG_MIE, p.ProductId, @Scale, 1
FROM cfg.Product p
WHERE p.BusinessUnitId=@DC AND p.Code IN ('CONC25','CONC5','CONC10');

INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'FixedAmountByUnitBand','LumpByUnitBandTopOverflow','Units','Amount'
FROM cfg.PolicyComponent c
WHERE c.PolicyVersionId=@PV AND c.ComponentType='ConcorOfferSlab';

DECLARE @co TABLE (ProdCode VARCHAR(50), SlabNo INT, Lower DECIMAL(18,4), Upper DECIMAL(18,4) NULL,
                   IsTop BIT, OutVal DECIMAL(18,4), TopBase DECIMAL(18,4) NULL, Label NVARCHAR(60));
INSERT INTO @co VALUES
-- Concor 2.5mg (p4) : flat lump per band; 36,001+ open band -> 27,000 (no overflow)
('CONC25',1,11000,15000,0,4500,NULL,N'11,000-15,000 -> 4,500'),
('CONC25',2,15001,20000,0,7500,NULL,N'15,001-20,000 -> 7,500'),
('CONC25',3,20001,25000,0,13000,NULL,N'20,001-25,000 -> 13,000'),
('CONC25',4,25001,30000,0,18000,NULL,N'25,001-30,000 -> 18,000'),
('CONC25',5,30001,36000,0,22000,NULL,N'30,001-36,000 -> 22,000'),
('CONC25',6,36001,NULL,0,27000,NULL,N'36,001+ -> 27,000'),
-- Concor 5 (p5) : lump per band; 43,001+ top -> 33,000 base + PKR 2 x units over 43,000
('CONC5',1,12000,17000,0,10000,NULL,N'12,000-17,000 -> 10,000'),
('CONC5',2,17001,23000,0,16000,NULL,N'17,001-23,000 -> 16,000'),
('CONC5',3,23001,27000,0,24000,NULL,N'23,001-27,000 -> 24,000'),
('CONC5',4,27001,31000,0,27000,NULL,N'27,001-31,000 -> 27,000'),
('CONC5',5,31001,35000,0,30000,NULL,N'31,001-35,000 -> 30,000'),
('CONC5',6,35001,43000,0,33000,NULL,N'35,001-43,000 -> 33,000'),
('CONC5',7,43001,NULL,1,2,43000,N'43,001+ -> 33,000 + 2/unit over 43,000'),
-- Concor 10 (p5) : lump per band; 4,001+ top -> 6,000 base + PKR 3 x units over 4,000
('CONC10',1,1000,1300,0,3500,NULL,N'1,000-1,300 -> 3,500'),
('CONC10',2,1301,1700,0,4500,NULL,N'1,301-1,700 -> 4,500'),
('CONC10',3,1701,2000,0,5000,NULL,N'1,701-2,000 -> 5,000'),
('CONC10',4,2001,2300,0,5500,NULL,N'2,001-2,300 -> 5,500'),
('CONC10',5,2301,2600,0,5800,NULL,N'2,301-2,600 -> 5,800'),
('CONC10',6,2601,4000,0,6000,NULL,N'2,601-4,000 -> 6,000'),
('CONC10',7,4001,NULL,1,3,4000,N'4,001+ -> 6,000 + 3/unit over 4,000');

INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, TopBaseThreshold, Label)
SELECT ss.SlabSetId, NULL, co.SlabNo, co.Lower, co.Upper, co.IsTop, co.OutVal, co.TopBase, co.Label
FROM @co co
JOIN cfg.Product p         ON p.BusinessUnitId=@DC AND p.Code=co.ProdCode
JOIN cfg.PolicyComponent c ON c.PolicyVersionId=@PV AND c.ProductId=p.ProductId AND c.ComponentType='ConcorOfferSlab'
JOIN cfg.SlabSet ss        ON ss.ComponentId=c.ComponentId;

/*=====================================================================================
  6) DISCOUNTED-SALES component (page 11) : per-pack unit slab over discounted units.
     The offer is identical for RMs responsible for one team or two (no RM multiplier).
=====================================================================================*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, RoleGroupId, AchievementScaleId, SequenceNo, ParamsJson)
VALUES (@PV,'DISC_SALES', N'Incentive for Discounted Sales (all products)', 'DiscountedSalesSlab', @RG_MIE, NULL, 4,
        N'{"appliesToDiscountedUnits":true,"rmMultiplierApplies":false}');

INSERT INTO cfg.SlabSet(PolicyVersionId, ComponentId, Code, Name, SlabKind, CalcMethod, MetricType, OutputType)
SELECT @PV, c.ComponentId, 'SS_'+c.Code, c.Name,
       'PerUnitByUnitBand','WholeQtyAtAchievedSlab','DiscountedUnits','PerPackRate'
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV AND c.Code='DISC_SALES';

INSERT INTO cfg.Slab(SlabSetId, QualifierKey, SlabNo, LowerBound, UpperBound, IsTopSlab, OutputValue, TopBaseThreshold, Label)
SELECT ss.SlabSetId, NULL, v.SlabNo, v.Lower, v.Upper, v.IsTop, v.Rate, v.TopBase, v.Label
FROM (VALUES
     (1,1.0,500.0,   CAST(0 AS BIT),20.0,CAST(NULL AS DECIMAL(18,4)),N'1-500'),
     (2,501.0,1000.0,CAST(0 AS BIT),18.0,CAST(NULL AS DECIMAL(18,4)),N'501-1,000'),
     (3,1001.0,NULL, CAST(1 AS BIT),15.0,CAST(1000 AS DECIMAL(18,4)),N'1,001+ (top)')
   ) v(SlabNo,Lower,Upper,IsTop,Rate,TopBase,Label)
CROSS APPLY (SELECT ss.SlabSetId FROM cfg.SlabSet ss
             JOIN cfg.PolicyComponent c ON c.ComponentId=ss.ComponentId
             WHERE c.PolicyVersionId=@PV AND c.Code='DISC_SALES') ss;

/*=====================================================================================
  7) BRAND VALUE INCENTIVES (page 10) : Azolam, Triphage XR  (FixedAmount by value%)
=====================================================================================*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, BrandFamilyId, SequenceNo, ParamsJson)
SELECT @PV,'BRAND_AZOLAM', N'Brand incentive - Azolam', 'BrandValueFixed', bf.BrandFamilyId, 2,
       N'{"sourceGrpId":"0131","sourcePrdIds":["130015","130020","130025"],"excludedFromBottomLine":true}'
FROM cfg.BrandFamily bf WHERE bf.BusinessUnitId=@DC AND bf.Code='AZOLAM';
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, BrandFamilyId, SequenceNo, ParamsJson)
SELECT @PV,'BRAND_TRIPHAGE', N'Brand incentive - Triphage XR', 'BrandValueFixed', bf.BrandFamilyId, 2,
       N'{"minBrandValue":64000,"sourceGrpId":"2051"}'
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

/*=====================================================================================
  8) TEAM-C BOTTOM-LINE REWARD (page 10) : by portfolio value achievement %.
=====================================================================================*/
INSERT INTO cfg.PolicyComponent(PolicyVersionId, Code, Name, ComponentType, SequenceNo, ParamsJson)
VALUES (@PV,'BOTTOMLINE_C', N'Team-C Bottom Line Achievement Reward', 'BottomLineReward', 3, N'{"team":"C"}');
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

/*=====================================================================================
  9) RM MULTIPLIERS (T&C page 14)
=====================================================================================*/
-- Per-pack: 1.5x / 0.825x of MIE rate, divided by #MIEs (pp.15-24 + T&C).
-- Concor offer-on-slab (p.20): RM lump & overflow = 1.5x / 0.825x of MIE offer, NOT divided (ranges scale x #MIEs).
-- Brand incentives (p.10, "For MIEs & RMs") and discounted sales (p.11): same offer for RMs, no multiplier.
INSERT INTO cfg.Multiplier(PolicyVersionId, Code, Name, AppliesToRoleGroupId, Condition, Factor, DivideByReportingCount, ComponentTypeFilter) VALUES
 (@PV,'RM_ONE_TEAM_PP',  N'RM single team = 1.5x MIE per-pack offer / #MIEs',  @RG_RM, 'ManagesOneTeam', 1.5000, 1, 'PerPackUnitSlab'),
 (@PV,'RM_TWO_TEAM_PP',  N'RM two teams = 0.825x MIE per-pack offer / #MIEs',  @RG_RM, 'ManagesTwoTeams',0.8250, 1, 'PerPackUnitSlab'),
 (@PV,'RM_ONE_TEAM_CO',  N'RM single team = 1.5x MIE Concor slab offer',       @RG_RM, 'ManagesOneTeam', 1.5000, 0, 'ConcorOfferSlab'),
 (@PV,'RM_TWO_TEAM_CO',  N'RM two teams = 0.825x MIE Concor slab offer',       @RG_RM, 'ManagesTwoTeams',0.8250, 0, 'ConcorOfferSlab');

-- RM achievement ranges are the MIE ranges multiplied by the number of MIEs reporting (pp.15-24).
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'RmRangeScaling','Employee','ReportingMieCount','>=',1,'GateContinue',7,
    N'RM unit-range scaling (pp.15-24): an RM''s slab From/To units = MIE range x number of MIEs reporting; Concor RM ranges likewise (p.20).',
    N'{"scaleUnitRangesByReportingCount":true,"appliesTo":["PerPackUnitSlab","ConcorOfferSlab"]}');

/*=====================================================================================
  10) DECLARATIVE BUSINESS RULES  (Additional Clauses p12 + T&C p14 + p13 focus rule)
      Mechanics implemented in 40_mdm_engine_v2.sql; declared here so the policy is
      fully self-describing / auditable and driven by configuration (no hardcoding).
=====================================================================================*/
-- Portfolio & brand 90% floors (clause 6 / T&C). Azolam excluded from bottom line (clause 1).
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson) VALUES
 (@PV, NULL, 'Eligibility', 'Portfolio','PortfolioValueAchPct','>=',90,'GateContinue',1,
    N'Bottom-line portfolio value achievement must be >= 90% to earn any product incentive (clause 6/T&C). Azolam excluded from bottom line (clause 1).',
    N'{"excludeBrandCodes":["AZOLAM"]}'),
 (@PV, NULL, 'Eligibility', 'Brand',    'BrandValueAchPct',    '>=',90,'GateContinue',2,
    N'Respective brand value achievement must be >= 90% to earn that brand/product incentive (clause 6/T&C).', NULL),
 (@PV, NULL, 'Disqualification','Employee','LeftDuringQuarter', '=', 1,'DisqualifyAll',3,
    N'Employee leaving before completing the quarter is not eligible (T&C).', NULL),
 (@PV, NULL, 'Eligibility','Employee','MinMonthsOnJob','>=',1,'GateContinue',4,
    N'New employees must complete >=1 month in the quarter; payout pro-rata (T&C).',
    N'{"proRata":true}');

-- Market sales only (T&C): institutional sales excluded from all metrics.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdText, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'Eligibility','Portfolio','SalesChannel','=',N'Market','GateContinue',5,
    N'Scheme applies to market sales only; institutional sales excluded (T&C).', N'{"excludeChannel":"Institutional"}');

-- Top-scale lock (T&C): top slab locks at 100% PB; slab calc applies up to 140% PB.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'Cap','Portfolio','TopSlabLockPct','<=',100,'GateContinue',6,
    N'Top-slab incentive locks at 100% PB; only slab calculation applies up to 140% PB (T&C).',
    N'{"topSlabLockPct":100,"slabCalcMaxPct":140}');

-- Clause 3 : combined-value tagging + graduated deduction (Sitaphage + Empaphage L + Glucophage XR).
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'CombinedValueDeduction','Brand','CombinedValueAchPct','>=',95,'GateContinue',10,
    N'Clause 3: Sitaphage + Empaphage L + Glucophage XR earned incentive tagged to their combined value achievement. 95-100%% = 100%%; each 1%% below 95%% deducts 5%% of each brand''s earned incentive down to 90%%; below 90%% pays 50%%.',
    N'{"brandCodes":["SITAPHAGE","EMPAPHAGEL","GLUCOXR"],"fullPct":95,"deductPerPctBelow":5,"floorPct":90,"belowFloorRetainPct":50}');

-- Clause 4 : GOLQ -ve target of Sitaphage or Empaphage L vs Q4-2025 -> not entitled.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'GolqGate','Brand','GolqTargetGrowthPct','>',0,'DisqualifyAll',11,
    N'Clause 4: An MIE with GOLQ -ve target (target <= Q4-2025 achievement) for Sitaphage or Empaphage L is not entitled to any incentive, unless regional target is GOLQ -ve or written DBU approval (exception flag).',
    N'{"brandCodes":["SITAPHAGE","EMPAPHAGEL"],"prevQuarter":"Q4-2025","exceptionParam":"GolqException"}');

-- Clause 5 : per-team focused-brand positive unit growth over last quarter.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'GrowthGate','FocusedBrand','UnitGrowthOverPrevQtr','>',0,'DisqualifyComponent',12,
    N'Clause 5: Team B & C MIEs/RMs earn focused-brand incentive only if unit-wise sales show positive growth over last quarter.',
    N'{"teamB":["CRESCOR","EMPAPHAGE","SITAPHAGEXR"],"teamC":["LODOPINV","LODOPINVHCT","TRIPHAGE","EMPAPHAGEM"]}');

-- Page 13 : 85% first-month focus-brand value requirement; trade-offer brands excluded.
INSERT INTO cfg.RuleDef(PolicyVersionId, ComponentId, RuleType, RuleScope, MetricCode, Operator, ThresholdNumeric, Effect, SequenceNo, Description, ParamsJson)
VALUES (@PV, NULL, 'FirstMonthGate','FocusedBrand','FirstMonthValueAchPct','>=',85,'DisqualifyComponent',13,
    N'Focus-brand policy (p13): >=85%% of focus-brand value target in the first month of the quarter required to qualify for quarterly incentive; brands on trade offer during the quarter are excluded from the first-month evaluation.',
    N'{"firstMonth":1,"excludeTradeOffer":true}');

/*------------------------------------------------- Period : Q1-2026 --------------*/
IF NOT EXISTS (SELECT 1 FROM cfg.Period WHERE CompanyId=@MDM AND Code='Q1-2026')
    INSERT INTO cfg.Period(CompanyId, PeriodType, Code, Name, StartDate, EndDate, FollowUpMonthStart, FollowUpMonthEnd)
    VALUES (@MDM,'Quarter','Q1-2026', N'Quarter 1 2026','2026-01-01','2026-03-31','2026-01-01','2026-01-31');

PRINT '39_mdm_dc_q1_2026.sql applied (MDM D&C Q1-2026 complete configuration).';
GO

/*------------------------------------------------- Config summary read-back -------*/
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @Pol INT = (SELECT PolicyId FROM cfg.Policy WHERE CompanyId=@MDM AND Code='MDM-DC-2026-Q1-OB');
DECLARE @PV  INT = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@Pol AND VersionNo=1);
SELECT 'PolicyVersionId' AS k, CAST(@PV AS VARCHAR(20)) AS v
UNION ALL SELECT 'BrandFamilies', CAST(COUNT(*) AS VARCHAR(20)) FROM cfg.BrandFamily bf JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId=bf.BusinessUnitId WHERE bu.CompanyId=@MDM
UNION ALL SELECT 'Products',      CAST(COUNT(*) AS VARCHAR(20)) FROM cfg.Product p JOIN cfg.BusinessUnit bu ON bu.BusinessUnitId=p.BusinessUnitId WHERE bu.CompanyId=@MDM;
SELECT c.ComponentType, COUNT(*) AS components,
       SUM((SELECT COUNT(*) FROM cfg.Slab s JOIN cfg.SlabSet ss2 ON ss2.SlabSetId=s.SlabSetId WHERE ss2.ComponentId=c.ComponentId)) AS slabs
FROM cfg.PolicyComponent c WHERE c.PolicyVersionId=@PV
GROUP BY c.ComponentType ORDER BY c.ComponentType;
GO
