/*====================================================================================
  12_seed_mdl_knights.sql  -  MDL KNIGHTS "Monthly Incentive" policy (May 2026)
  ------------------------------------------------------------------------------------
  Demonstrates that the policy builder is DATA-DRIVEN: a brand-new policy TYPE
  (MonthlyPerPack) with a different shape -- per-product per-pack TM incentive banded
  by product value-achievement, PLUS value-wise FM/SM/HOS fixed amounts per brand with
  cut-off + discount-contribution deduction rules -- is expressed ENTIRELY as rows in
  the existing cfg.* tables. No new tables and no engine code are required to represent
  it. (A MonthlyPerPack evaluator is a separate task; calc.usp_RunPolicy already
  dispatches unknown types with a clear 'No engine for PolicyType' log, so this is safe.)

  Idempotent: re-running rebuilds the Knights policy version cleanly.
  Source: "12. KN Monthly Incentive May'26.xlsx" (Product wise + Summary sheets).
====================================================================================*/
USE IncentiveEngine;
GO
SET NOCOUNT ON;

DECLARE @CompanyId INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
IF @CompanyId IS NULL BEGIN RAISERROR('MDL company not found; run 04_seed_mdl.sql first.',16,1); RETURN; END

/*---- Business unit: KNIGHTS ----*/
IF NOT EXISTS (SELECT 1 FROM cfg.BusinessUnit WHERE CompanyId=@CompanyId AND Code='KNIGHTS')
    INSERT cfg.BusinessUnit(CompanyId,Code,Name,IsActive) VALUES(@CompanyId,'KNIGHTS',N'Knights',1);
DECLARE @BU INT = (SELECT BusinessUnitId FROM cfg.BusinessUnit WHERE CompanyId=@CompanyId AND Code='KNIGHTS');

/*---- Role groups (reuse existing MDL groups) ----*/
DECLARE @RG_TM INT = (SELECT RoleGroupId FROM cfg.RoleGroup WHERE CompanyId=@CompanyId AND Code='TM');

/*---- Period: May 2026 (monthly) ----*/
IF NOT EXISTS (SELECT 1 FROM cfg.Period WHERE CompanyId=@CompanyId AND Code='May-2026')
    INSERT cfg.Period(CompanyId,PeriodType,Code,Name,StartDate,EndDate)
    VALUES(@CompanyId,'Month','May-2026',N'May 2026','2026-05-01','2026-05-31');
DECLARE @Period INT = (SELECT PeriodId FROM cfg.Period WHERE CompanyId=@CompanyId AND Code='May-2026');

/*---- Brand families (under KNIGHTS) ----*/
DECLARE @bf TABLE(Code VARCHAR(40), Name NVARCHAR(150));
INSERT @bf VALUES(N'KN_ORPASE',N'Orpase');
INSERT @bf VALUES(N'KN_CALONED',N'Cal One D');
INSERT @bf VALUES(N'KN_PROXEN',N'Proxen');
INSERT @bf VALUES(N'KN_DOWVENT',N'Dowvent & Dowvent-S');
INSERT @bf VALUES(N'KN_DYDROVA',N'Dydrova');
MERGE cfg.BrandFamily AS t
USING (SELECT @BU AS BU, Code, Name FROM @bf) AS s
   ON t.BusinessUnitId=s.BU AND t.Code=s.Code
WHEN NOT MATCHED THEN INSERT(BusinessUnitId,Code,Name,IsFocused) VALUES(s.BU,s.Code,s.Name,1)
WHEN MATCHED THEN UPDATE SET Name=s.Name, IsFocused=1;

/*---- Products (under KNIGHTS, linked to brand family) ----*/
DECLARE @pr TABLE(Code VARCHAR(50), Name NVARCHAR(200), BrandCode VARCHAR(40));
INSERT @pr VALUES(N'KN_ORP_TAB200',N'Orpase Tablets 200mg',N'KN_ORPASE');
INSERT @pr VALUES(N'KN_ORP_CAP400',N'Orpase Capsules 400mg',N'KN_ORPASE');
INSERT @pr VALUES(N'KN_ORP_SUS100',N'Orpase Suspension 100mg 30ml',N'KN_ORPASE');
INSERT @pr VALUES(N'KN_ORP_DSS200',N'Orpase DS Suspension 200mg',N'KN_ORPASE');
INSERT @pr VALUES(N'KN_CAL_SUS120',N'Cal One-D Suspension 120ml',N'KN_CALONED');
INSERT @pr VALUES(N'KN_CAL_TAB830',N'Cal One-D Tablets 830mg',N'KN_CALONED');
INSERT @pr VALUES(N'KN_PRX_TAB250',N'Proxen Tab 250mg',N'KN_PROXEN');
INSERT @pr VALUES(N'KN_PRX_TAB500',N'Proxen Tab 500mg',N'KN_PROXEN');
INSERT @pr VALUES(N'KN_DOW_2ML',N'Dowvent 0.5mg/2ml',N'KN_DOWVENT');
INSERT @pr VALUES(N'KN_DOWS_3ML',N'Dowvent-S 0.5mg/3ml',N'KN_DOWVENT');
INSERT @pr VALUES(N'KN_DYDROVA',N'Dydrova',N'KN_DYDROVA');
MERGE cfg.Product AS t
USING (SELECT @BU AS BU, p.Code, p.Name, bf.BrandFamilyId
       FROM @pr p JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=@BU AND bf.Code=p.BrandCode) AS s
   ON t.BusinessUnitId=s.BU AND t.Code=s.Code
WHEN NOT MATCHED THEN INSERT(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch,IsActive)
                       VALUES(s.BU,s.BrandFamilyId,s.Code,s.Name,1,0,1)
WHEN MATCHED THEN UPDATE SET BrandFamilyId=s.BrandFamilyId, Name=s.Name, IsFocusedBrand=1;

/*---- Brand-aggregate pseudo-products (IsNewLaunch=1 marks them). One per value-wise
       brand slot; they carry the Summary brand-level value achievement + (Orpase/Cal One)
       discount contribution used by BOTH the TM per-pack cap and the FM/SM/HOS value-wise
       lookup. Dowvent and Dowvent-S share a family but get separate aggregates. ----*/
DECLARE @bpr TABLE(Code VARCHAR(50), Name NVARCHAR(200), BrandCode VARCHAR(40));
INSERT @bpr VALUES(N'KN_ORPASE_BR',N'Orpase (brand aggregate)',N'KN_ORPASE');
INSERT @bpr VALUES(N'KN_CALONED_BR',N'Cal One D (brand aggregate)',N'KN_CALONED');
INSERT @bpr VALUES(N'KN_PROXEN_BR',N'Proxen (brand aggregate)',N'KN_PROXEN');
INSERT @bpr VALUES(N'KN_DOWVENT_BR',N'Dowvent (brand aggregate)',N'KN_DOWVENT');
INSERT @bpr VALUES(N'KN_DOWVENTS_BR',N'Dowvent-S (brand aggregate)',N'KN_DOWVENT');
INSERT @bpr VALUES(N'KN_DYDROVA_BR',N'Dydrova (brand aggregate)',N'KN_DYDROVA');
MERGE cfg.Product AS t
USING (SELECT @BU AS BU, p.Code, p.Name, bf.BrandFamilyId
       FROM @bpr p JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=@BU AND bf.Code=p.BrandCode) AS s
   ON t.BusinessUnitId=s.BU AND t.Code=s.Code
WHEN NOT MATCHED THEN INSERT(BusinessUnitId,BrandFamilyId,Code,Name,IsFocusedBrand,IsNewLaunch,IsActive)
                       VALUES(s.BU,s.BrandFamilyId,s.Code,s.Name,0,1,1)
WHEN MATCHED THEN UPDATE SET BrandFamilyId=s.BrandFamilyId, Name=s.Name, IsNewLaunch=1;

/*---- Policy + version (rebuild clean) ----*/
IF NOT EXISTS (SELECT 1 FROM cfg.Policy WHERE CompanyId=@CompanyId AND Code='MDL-KN-2026')
    INSERT cfg.Policy(CompanyId,BusinessUnitId,Code,Name,PolicyType,Frequency,IsActive)
    VALUES(@CompanyId,@BU,'MDL-KN-2026',N'MDL Knights Monthly Incentive 2026','MonthlyPerPack','Monthly',1);
DECLARE @PolicyId INT = (SELECT PolicyId FROM cfg.Policy WHERE CompanyId=@CompanyId AND Code='MDL-KN-2026');

DECLARE @PV INT = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@PolicyId AND VersionNo=1);
IF @PV IS NOT NULL
BEGIN
    DELETE s  FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId=@PV;
    DELETE FROM cfg.FocusedBrandQualifier WHERE ComponentId IN (SELECT ComponentId FROM cfg.PolicyComponent WHERE PolicyVersionId=@PV);
    DELETE FROM cfg.SlabSet        WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.RuleDef         WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.Multiplier      WHERE PolicyVersionId=@PV;
    DELETE FROM cfg.PolicyComponent WHERE PolicyVersionId=@PV;
END
ELSE
BEGIN
    INSERT cfg.PolicyVersion(PolicyId,VersionNo,EffectiveFrom,EffectiveTo,Status,ApprovedBy,Notes)
    VALUES(@PolicyId,1,'2026-05-01',NULL,'Active',N'Knights BU Head',
           N'Knights monthly: product-wise per-pack (TM, banded by product value-ach) + value-wise FM/SM/HOS per brand (Orpase/Cal One D/Proxen) with cut-off and discount-contribution deduction.');
    SET @PV = (SELECT PolicyVersionId FROM cfg.PolicyVersion WHERE PolicyId=@PolicyId AND VersionNo=1);
END

/*---- Components ----*/
DECLARE @comp TABLE(Code VARCHAR(50), Name NVARCHAR(200), CompType VARCHAR(40),
                    RoleGroupCode VARCHAR(30) NULL, ProductCode VARCHAR(50) NULL,
                    BrandCode VARCHAR(40) NULL, Seq INT, ParamsJson NVARCHAR(MAX) NULL);
INSERT @comp VALUES(N'PP_KN_ORP_TAB200',N'Per-pack (TM) - Orpase Tablets 200mg',N'PerPackUnitSlab',N'TM',N'KN_ORP_TAB200',N'KN_ORPASE',10,NULL);
INSERT @comp VALUES(N'PP_KN_ORP_CAP400',N'Per-pack (TM) - Orpase Capsules 400mg',N'PerPackUnitSlab',N'TM',N'KN_ORP_CAP400',N'KN_ORPASE',10,NULL);
INSERT @comp VALUES(N'PP_KN_ORP_SUS100',N'Per-pack (TM) - Orpase Suspension 100mg 30ml',N'PerPackUnitSlab',N'TM',N'KN_ORP_SUS100',N'KN_ORPASE',10,NULL);
INSERT @comp VALUES(N'PP_KN_ORP_DSS200',N'Per-pack (TM) - Orpase DS Suspension 200mg',N'PerPackUnitSlab',N'TM',N'KN_ORP_DSS200',N'KN_ORPASE',10,NULL);
INSERT @comp VALUES(N'PP_KN_CAL_SUS120',N'Per-pack (TM) - Cal One-D Suspension 120ml',N'PerPackUnitSlab',N'TM',N'KN_CAL_SUS120',N'KN_CALONED',10,NULL);
INSERT @comp VALUES(N'PP_KN_CAL_TAB830',N'Per-pack (TM) - Cal One-D Tablets 830mg',N'PerPackUnitSlab',N'TM',N'KN_CAL_TAB830',N'KN_CALONED',10,NULL);
INSERT @comp VALUES(N'PP_KN_PRX_TAB250',N'Per-pack (TM) - Proxen Tab 250mg',N'PerPackUnitSlab',N'TM',N'KN_PRX_TAB250',N'KN_PROXEN',10,NULL);
INSERT @comp VALUES(N'PP_KN_PRX_TAB500',N'Per-pack (TM) - Proxen Tab 500mg',N'PerPackUnitSlab',N'TM',N'KN_PRX_TAB500',N'KN_PROXEN',10,NULL);
INSERT @comp VALUES(N'PP_KN_DOW_2ML',N'Per-pack (TM) - Dowvent 0.5mg/2ml',N'PerPackUnitSlab',N'TM',N'KN_DOW_2ML',N'KN_DOWVENT',10,NULL);
INSERT @comp VALUES(N'PP_KN_DOWS_3ML',N'Per-pack (TM) - Dowvent-S 0.5mg/3ml',N'PerPackUnitSlab',N'TM',N'KN_DOWS_3ML',N'KN_DOWVENT',10,NULL);
INSERT @comp VALUES(N'PP_KN_DYDROVA',N'Per-pack (TM) - Dydrova',N'PerPackUnitSlab',N'TM',N'KN_DYDROVA',N'KN_DYDROVA',10,NULL);
INSERT @comp VALUES(N'VW_ORPASE',N'Value-wise FM/SM/HOS - Orpase',N'BrandValueFixed',NULL,N'KN_ORPASE_BR',N'KN_ORPASE',20,N'{"perPackCutoffDisc":50.5,"perPackCap":8000,"perPackCapAchPct":100,"vwDiscFull":50.5,"vwDiscZero":55.0}');
INSERT @comp VALUES(N'VW_CALONED',N'Value-wise FM/SM/HOS - Cal One D',N'BrandValueFixed',NULL,N'KN_CALONED_BR',N'KN_CALONED',20,N'{"perPackCutoffDisc":45.5,"perPackCap":8000,"perPackCapAchPct":100,"vwDiscFull":45.5,"vwDiscZero":50.0}');
INSERT @comp VALUES(N'VW_PROXEN',N'Value-wise FM/SM/HOS - Proxen',N'BrandValueFixed',NULL,N'KN_PROXEN_BR',N'KN_PROXEN',20,NULL);
INSERT @comp VALUES(N'VW_DOWVENT',N'Value-wise FM/SM/HOS - Dowvent',N'BrandValueFixed',NULL,N'KN_DOWVENT_BR',N'KN_DOWVENT',20,NULL);
INSERT @comp VALUES(N'VW_DOWVENTS',N'Value-wise FM/SM/HOS - Dowvent-S',N'BrandValueFixed',NULL,N'KN_DOWVENTS_BR',N'KN_DOWVENT',20,NULL);
INSERT @comp VALUES(N'VW_DYDROVA',N'Value-wise FM/SM/HOS - Dydrova',N'BrandValueFixed',NULL,N'KN_DYDROVA_BR',N'KN_DYDROVA',20,NULL);
INSERT cfg.PolicyComponent(PolicyVersionId,Code,Name,ComponentType,RoleGroupId,ProductId,BrandFamilyId,SequenceNo,IsActive,ParamsJson)
SELECT @PV, c.Code, c.Name, c.CompType,
       rg.RoleGroupId,
       p.ProductId,
       bf.BrandFamilyId,
       c.Seq, 1, c.ParamsJson
FROM @comp c
LEFT JOIN cfg.RoleGroup   rg ON rg.CompanyId=@CompanyId AND rg.Code=c.RoleGroupCode
LEFT JOIN cfg.Product      p ON p.BusinessUnitId=@BU AND p.Code=c.ProductCode
LEFT JOIN cfg.BrandFamily bf ON bf.BusinessUnitId=@BU AND bf.Code=c.BrandCode;

/*---- Slab sets ----*/
DECLARE @set TABLE(CompCode VARCHAR(50), Code VARCHAR(80), Name NVARCHAR(200),
                   SlabKind VARCHAR(40), CalcMethod VARCHAR(40), MetricType VARCHAR(40), OutputType VARCHAR(20));
INSERT @set VALUES(N'PP_KN_ORP_TAB200',N'SS_PP_KN_ORP_TAB200',N'Per-pack rate table - Orpase Tablets 200mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_ORP_CAP400',N'SS_PP_KN_ORP_CAP400',N'Per-pack rate table - Orpase Capsules 400mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_ORP_SUS100',N'SS_PP_KN_ORP_SUS100',N'Per-pack rate table - Orpase Suspension 100mg 30ml',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_ORP_DSS200',N'SS_PP_KN_ORP_DSS200',N'Per-pack rate table - Orpase DS Suspension 200mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_CAL_SUS120',N'SS_PP_KN_CAL_SUS120',N'Per-pack rate table - Cal One-D Suspension 120ml',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_CAL_TAB830',N'SS_PP_KN_CAL_TAB830',N'Per-pack rate table - Cal One-D Tablets 830mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_PRX_TAB250',N'SS_PP_KN_PRX_TAB250',N'Per-pack rate table - Proxen Tab 250mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_PRX_TAB500',N'SS_PP_KN_PRX_TAB500',N'Per-pack rate table - Proxen Tab 500mg',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_DOW_2ML',N'SS_PP_KN_DOW_2ML',N'Per-pack rate table - Dowvent 0.5mg/2ml',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_DOWS_3ML',N'SS_PP_KN_DOWS_3ML',N'Per-pack rate table - Dowvent-S 0.5mg/3ml',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'PP_KN_DYDROVA',N'SS_PP_KN_DYDROVA',N'Per-pack rate table - Dydrova',N'PerUnitByValueBand',N'WholeQtyAtAchievedSlab',N'ProductValueAchievementPct',N'PerPackRate');
INSERT @set VALUES(N'VW_ORPASE',N'SS_VW_ORPASE',N'Value-wise amount table - Orpase',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT @set VALUES(N'VW_CALONED',N'SS_VW_CALONED',N'Value-wise amount table - Cal One D',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT @set VALUES(N'VW_PROXEN',N'SS_VW_PROXEN',N'Value-wise amount table - Proxen',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT @set VALUES(N'VW_DOWVENT',N'SS_VW_DOWVENT',N'Value-wise amount table - Dowvent',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT @set VALUES(N'VW_DOWVENTS',N'SS_VW_DOWVENTS',N'Value-wise amount table - Dowvent-S',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT @set VALUES(N'VW_DYDROVA',N'SS_VW_DYDROVA',N'Value-wise amount table - Dydrova',N'FixedAmountByValueRangeByDesignation',N'LookupFixedAmount',N'BrandValueAchievementPct',N'Amount');
INSERT cfg.SlabSet(PolicyVersionId,ComponentId,Code,Name,SlabKind,CalcMethod,MetricType,OutputType)
SELECT @PV, pc.ComponentId, s.Code, s.Name, s.SlabKind, s.CalcMethod, s.MetricType, s.OutputType
FROM @set s JOIN cfg.PolicyComponent pc ON pc.PolicyVersionId=@PV AND pc.Code=s.CompCode;

/*---- Slabs ----*/
DECLARE @slab TABLE(SetCode VARCHAR(80), QualifierKey VARCHAR(20) NULL, SlabNo INT,
                    Lower DECIMAL(18,4), Upper DECIMAL(18,4) NULL, IsTop BIT, Output DECIMAL(18,4), Label NVARCHAR(60));
INSERT @slab VALUES(N'SS_PP_KN_ORP_TAB200',NULL,1,89.5,94.4999,0,8,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_TAB200',NULL,2,94.5,99.4999,0,12,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_TAB200',NULL,3,99.5,106.4999,0,16,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_TAB200',NULL,4,106.5,NULL,1,20,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_ORP_CAP400',NULL,1,89.5,94.4999,0,8,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_CAP400',NULL,2,94.5,99.4999,0,12,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_CAP400',NULL,3,99.5,106.4999,0,15,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_CAP400',NULL,4,106.5,NULL,1,20,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_ORP_SUS100',NULL,1,89.5,94.4999,0,5,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_SUS100',NULL,2,94.5,99.4999,0,7,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_SUS100',NULL,3,99.5,106.4999,0,10,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_SUS100',NULL,4,106.5,NULL,1,15,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_ORP_DSS200',NULL,1,89.5,94.4999,0,8,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_DSS200',NULL,2,94.5,99.4999,0,12,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_DSS200',NULL,3,99.5,106.4999,0,15,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_ORP_DSS200',NULL,4,106.5,NULL,1,20,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_CAL_SUS120',NULL,1,89.5,94.4999,0,6,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_SUS120',NULL,2,94.5,99.4999,0,8,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_SUS120',NULL,3,99.5,106.4999,0,13,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_SUS120',NULL,4,106.5,NULL,1,15,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_CAL_TAB830',NULL,1,89.5,94.4999,0,5,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_TAB830',NULL,2,94.5,99.4999,0,9,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_TAB830',NULL,3,99.5,106.4999,0,14,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_CAL_TAB830',NULL,4,106.5,NULL,1,17,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB250',NULL,1,89.5,94.4999,0,5,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB250',NULL,2,94.5,99.4999,0,7,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB250',NULL,3,99.5,106.4999,0,10,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB250',NULL,4,106.5,NULL,1,12,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB500',NULL,1,89.5,94.4999,0,7,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB500',NULL,2,94.5,99.4999,0,9,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB500',NULL,3,99.5,106.4999,0,15,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_PRX_TAB500',NULL,4,106.5,NULL,1,20,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_DOW_2ML',NULL,1,89.5,94.4999,0,15,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_DOW_2ML',NULL,2,94.5,99.4999,0,18,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_DOW_2ML',NULL,3,99.5,106.4999,0,20,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_DOW_2ML',NULL,4,106.5,NULL,1,35,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_DOWS_3ML',NULL,1,89.5,94.4999,0,18,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_DOWS_3ML',NULL,2,94.5,99.4999,0,22,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_DOWS_3ML',NULL,3,99.5,106.4999,0,25,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_DOWS_3ML',NULL,4,106.5,NULL,1,40,N'107% & Above');
INSERT @slab VALUES(N'SS_PP_KN_DYDROVA',NULL,1,89.5,94.4999,0,10,N'90%-94%');
INSERT @slab VALUES(N'SS_PP_KN_DYDROVA',NULL,2,94.5,99.4999,0,20,N'95%-99%');
INSERT @slab VALUES(N'SS_PP_KN_DYDROVA',NULL,3,99.5,106.4999,0,30,N'100%-106%');
INSERT @slab VALUES(N'SS_PP_KN_DYDROVA',NULL,4,106.5,NULL,1,45,N'107% & Above');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'FM',1,94.5,99.4999,0,8000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'FM',2,99.5,105.4999,0,10000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'FM',3,105.5,NULL,1,20000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'SM',1,94.5,99.4999,0,12500,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'SM',2,99.5,105.4999,0,15000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'SM',3,105.5,NULL,1,30000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'HOS',1,94.5,99.4999,0,15000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'HOS',2,99.5,105.4999,0,20000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_ORPASE',N'HOS',3,105.5,NULL,1,40000,N'HOS 106% & Above');
INSERT @slab VALUES(N'SS_VW_CALONED',N'FM',1,94.5,99.4999,0,15000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'FM',2,99.5,105.4999,0,20000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'FM',3,105.5,NULL,1,35000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_CALONED',N'SM',1,94.5,99.4999,0,17000,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'SM',2,99.5,105.4999,0,25000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'SM',3,105.5,NULL,1,40000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_CALONED',N'HOS',1,94.5,99.4999,0,20000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'HOS',2,99.5,105.4999,0,30000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_CALONED',N'HOS',3,105.5,NULL,1,45000,N'HOS 106% & Above');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'FM',1,94.5,99.4999,0,8000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'FM',2,99.5,105.4999,0,10000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'FM',3,105.5,NULL,1,20000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'SM',1,94.5,99.4999,0,12000,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'SM',2,99.5,105.4999,0,15000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'SM',3,105.5,NULL,1,25000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'HOS',1,94.5,99.4999,0,12000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'HOS',2,99.5,105.4999,0,15000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_PROXEN',N'HOS',3,105.5,NULL,1,30000,N'HOS 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'FM',1,94.5,99.4999,0,10000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'FM',2,99.5,105.4999,0,15000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'FM',3,105.5,NULL,1,25000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'SM',1,94.5,99.4999,0,15000,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'SM',2,99.5,105.4999,0,18000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'SM',3,105.5,NULL,1,30000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'HOS',1,94.5,99.4999,0,15000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'HOS',2,99.5,105.4999,0,20000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENT',N'HOS',3,105.5,NULL,1,30000,N'HOS 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'FM',1,94.5,99.4999,0,15000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'FM',2,99.5,105.4999,0,20000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'FM',3,105.5,NULL,1,35000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'SM',1,94.5,99.4999,0,20000,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'SM',2,99.5,105.4999,0,30000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'SM',3,105.5,NULL,1,45000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'HOS',1,94.5,99.4999,0,25000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'HOS',2,99.5,105.4999,0,50000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_DOWVENTS',N'HOS',3,105.5,NULL,1,65000,N'HOS 106% & Above');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'FM',1,94.5,99.4999,0,10000,N'FM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'FM',2,99.5,105.4999,0,25000,N'FM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'FM',3,105.5,NULL,1,40000,N'FM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'SM',1,94.5,99.4999,0,15000,N'SM 95%-99%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'SM',2,99.5,105.4999,0,35000,N'SM 100%-105%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'SM',3,105.5,NULL,1,50000,N'SM 106% & Above');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'HOS',1,94.5,99.4999,0,20000,N'HOS 95%-99%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'HOS',2,99.5,105.4999,0,50000,N'HOS 100%-105%');
INSERT @slab VALUES(N'SS_VW_DYDROVA',N'HOS',3,105.5,NULL,1,70000,N'HOS 106% & Above');
INSERT cfg.Slab(SlabSetId,QualifierKey,SlabNo,LowerBound,UpperBound,IsTopSlab,OutputValue,TopBaseThreshold,Label)
SELECT ss.SlabSetId, s.QualifierKey, s.SlabNo, s.Lower, s.Upper, s.IsTop, s.Output, NULL, s.Label
FROM @slab s JOIN cfg.SlabSet ss ON ss.PolicyVersionId=@PV AND ss.Code=s.SetCode;

/*---- Rules ----*/
DECLARE @rule TABLE(CompCode VARCHAR(50) NULL, RuleType VARCHAR(40), RuleScope VARCHAR(30), MetricCode VARCHAR(60),
                    Operator VARCHAR(10), ThresholdNumeric DECIMAL(18,4) NULL, Effect VARCHAR(30), Seq INT,
                    Descr NVARCHAR(300), ParamsJson NVARCHAR(MAX) NULL);
INSERT @rule VALUES(N'VW_ORPASE',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Orpase: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(N'VW_ORPASE',N'DiscountCap',N'Brand',N'DiscountedSalesContribPct',N'>',50.5,N'ReduceComponent',2,N'Orpase: discounted-sales contribution over 50.5% reduces the value-wise amount (to 5% up to 55.0%, then to 0%).',N'{"metric":"DiscountedSalesContribPct","fullAtOrBelowPct":50.5,"zeroAtOrAbovePct":55.0,"partialFactor":0.05}');
INSERT @rule VALUES(N'VW_CALONED',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Cal One D: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(N'VW_CALONED',N'DiscountCap',N'Brand',N'DiscountedSalesContribPct',N'>',45.5,N'ReduceComponent',2,N'Cal One D: discounted-sales contribution over 45.5% reduces the value-wise amount (to 5% up to 50.0%, then to 0%).',N'{"metric":"DiscountedSalesContribPct","fullAtOrBelowPct":45.5,"zeroAtOrAbovePct":50.0,"partialFactor":0.05}');
INSERT @rule VALUES(N'VW_PROXEN',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Proxen: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(N'VW_DOWVENT',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Dowvent: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(N'VW_DOWVENTS',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Dowvent-S: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(N'VW_DYDROVA',N'QualitativeGate',N'Brand',N'BrandValueAchPct',N'>=',94.5,N'GateContinue',1,N'Dydrova: brand value achievement must reach 94.5% to earn the value-wise amount.',NULL);
INSERT @rule VALUES(NULL,N'Disqualification',N'Employee',N'LeftDuringMonth',N'=',1,N'DisqualifyAll',1,N'Left the organisation during the month -> not eligible.',NULL);
INSERT @rule VALUES(NULL,N'DiscountCap',N'Product',N'DiscountedSalesContribPct',N'<=',50.5,N'GateContinue',2,N'Product-wise per-pack cut-off: discounted-sales contribution must be <= 50.5%.',NULL);
INSERT cfg.RuleDef(PolicyVersionId,ComponentId,RuleType,RuleScope,MetricCode,Operator,ThresholdNumeric,ThresholdText,Effect,SequenceNo,Description,ParamsJson)
SELECT @PV, pc.ComponentId, r.RuleType, r.RuleScope, r.MetricCode, r.Operator, r.ThresholdNumeric, NULL, r.Effect, r.Seq, r.Descr, r.ParamsJson
FROM @rule r
LEFT JOIN cfg.PolicyComponent pc ON pc.PolicyVersionId=@PV AND pc.Code=r.CompCode;

/*---- Summary ----*/
SELECT 'KNIGHTS policy built' AS info, @PV AS PolicyVersionId,
       (SELECT COUNT(*) FROM cfg.PolicyComponent WHERE PolicyVersionId=@PV) AS Components,
       (SELECT COUNT(*) FROM cfg.SlabSet WHERE PolicyVersionId=@PV) AS SlabSets,
       (SELECT COUNT(*) FROM cfg.Slab s JOIN cfg.SlabSet ss ON ss.SlabSetId=s.SlabSetId WHERE ss.PolicyVersionId=@PV) AS Slabs,
       (SELECT COUNT(*) FROM cfg.RuleDef WHERE PolicyVersionId=@PV) AS Rules,
       (SELECT COUNT(*) FROM cfg.Product p JOIN cfg.BrandFamily bf ON bf.BrandFamilyId=p.BrandFamilyId WHERE bf.BusinessUnitId=@BU) AS KnightsProducts;
PRINT '12_seed_mdl_knights.sql applied.';
GO
