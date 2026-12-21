/*====================================================================================
  01_schema_core.sql   -   Core configuration entities (the organisation model)
  ------------------------------------------------------------------------------------
  These tables are company-agnostic. MDL and MDM are just rows in cfg.Company; every
  entity below hangs off a CompanyId so the two companies never collide and a third
  company can be added purely as data.
====================================================================================*/
USE IncentiveEngine;
GO

/*----------------------------------------------------------------------------------
  Global teardown (child -> parent) so a full re-run of 01-07 is always clean.
  FKs span the schema files, so everything is dropped here before anything is built.
----------------------------------------------------------------------------------*/
IF OBJECT_ID('audit.ExecutionLog')             IS NOT NULL DROP TABLE audit.ExecutionLog;
IF OBJECT_ID('audit.ConfigHistory')            IS NOT NULL DROP TABLE audit.ConfigHistory;
IF OBJECT_ID('calc.UccPriorQuarter')           IS NOT NULL DROP TABLE calc.UccPriorQuarter;
IF OBJECT_ID('calc.UccMonthly')                IS NOT NULL DROP TABLE calc.UccMonthly;
IF OBJECT_ID('calc.CalculationResultDetail')   IS NOT NULL DROP TABLE calc.CalculationResultDetail;
IF OBJECT_ID('calc.CalculationResult')         IS NOT NULL DROP TABLE calc.CalculationResult;
IF OBJECT_ID('calc.ExecutionRun')              IS NOT NULL DROP TABLE calc.ExecutionRun;
IF OBJECT_ID('calc.SalesActual')               IS NOT NULL DROP TABLE calc.SalesActual;
IF OBJECT_ID('calc.Employee')                  IS NOT NULL DROP TABLE calc.Employee;
IF OBJECT_ID('cfg.FocusedBrandQualifier')      IS NOT NULL DROP TABLE cfg.FocusedBrandQualifier;
IF OBJECT_ID('cfg.RuleDef')                    IS NOT NULL DROP TABLE cfg.RuleDef;
IF OBJECT_ID('cfg.Slab')                       IS NOT NULL DROP TABLE cfg.Slab;
IF OBJECT_ID('cfg.SlabSet')                    IS NOT NULL DROP TABLE cfg.SlabSet;
IF OBJECT_ID('cfg.PolicyComponent')            IS NOT NULL DROP TABLE cfg.PolicyComponent;
IF OBJECT_ID('cfg.AchievementBonusPoint')      IS NOT NULL DROP TABLE cfg.AchievementBonusPoint;
IF OBJECT_ID('cfg.AchievementBonusScale')      IS NOT NULL DROP TABLE cfg.AchievementBonusScale;
IF OBJECT_ID('cfg.Multiplier')                 IS NOT NULL DROP TABLE cfg.Multiplier;
IF OBJECT_ID('cfg.Period')                     IS NOT NULL DROP TABLE cfg.Period;
IF OBJECT_ID('cfg.PolicyVersion')              IS NOT NULL DROP TABLE cfg.PolicyVersion;
IF OBJECT_ID('cfg.Policy')                     IS NOT NULL DROP TABLE cfg.Policy;
IF OBJECT_ID('cfg.Product')                    IS NOT NULL DROP TABLE cfg.Product;
IF OBJECT_ID('cfg.BrandFamily')                IS NOT NULL DROP TABLE cfg.BrandFamily;
IF OBJECT_ID('cfg.Role')                       IS NOT NULL DROP TABLE cfg.Role;
IF OBJECT_ID('cfg.RoleGroup')                  IS NOT NULL DROP TABLE cfg.RoleGroup;
IF OBJECT_ID('cfg.BusinessUnit')               IS NOT NULL DROP TABLE cfg.BusinessUnit;
IF OBJECT_ID('cfg.Company')                    IS NOT NULL DROP TABLE cfg.Company;
GO

/*------------------------------------------------------------------ Company ------*/
CREATE TABLE cfg.Company
(
    CompanyId   INT IDENTITY(1,1) CONSTRAINT PK_Company PRIMARY KEY,
    Code        VARCHAR(20)  NOT NULL CONSTRAINT UQ_Company_Code UNIQUE,  -- 'MDL','MDM'
    Name        NVARCHAR(150) NOT NULL,
    IsActive    BIT NOT NULL CONSTRAINT DF_Company_IsActive DEFAULT(1),
    CreatedAt   DATETIME2(0) NOT NULL CONSTRAINT DF_Company_CreatedAt DEFAULT(SYSUTCDATETIME())
);
GO

/*------------------------------------------------------- Business Unit ----------*/
-- MDL: BH-1, BH-2 (quarterly), KNIGHTS (monthly).   MDM: D&C.
IF OBJECT_ID('cfg.BusinessUnit') IS NOT NULL DROP TABLE cfg.BusinessUnit;
GO
CREATE TABLE cfg.BusinessUnit
(
    BusinessUnitId INT IDENTITY(1,1) CONSTRAINT PK_BusinessUnit PRIMARY KEY,
    CompanyId      INT NOT NULL CONSTRAINT FK_BU_Company REFERENCES cfg.Company(CompanyId),
    Code           VARCHAR(30)  NOT NULL,
    Name           NVARCHAR(150) NOT NULL,
    IsActive       BIT NOT NULL CONSTRAINT DF_BU_IsActive DEFAULT(1),
    CONSTRAINT UQ_BU_Company_Code UNIQUE (CompanyId, Code)
);
GO

/*------------------------------------------------- Role group & Role ------------*/
-- Incentive tables are keyed by a *role group*, not an individual title.
-- MDL groups: TM (TM/STM/AFM), FM (FM/SFM), SM_HOS (SM/SSM & HOS).
-- MDM groups: MIE (MIE/Sr.MIE), RM.
IF OBJECT_ID('cfg.Role')      IS NOT NULL DROP TABLE cfg.Role;
IF OBJECT_ID('cfg.RoleGroup') IS NOT NULL DROP TABLE cfg.RoleGroup;
GO
CREATE TABLE cfg.RoleGroup
(
    RoleGroupId INT IDENTITY(1,1) CONSTRAINT PK_RoleGroup PRIMARY KEY,
    CompanyId   INT NOT NULL CONSTRAINT FK_RoleGroup_Company REFERENCES cfg.Company(CompanyId),
    Code        VARCHAR(30)  NOT NULL,
    Name        NVARCHAR(100) NOT NULL,
    IsSupervisor BIT NOT NULL CONSTRAINT DF_RoleGroup_IsSup DEFAULT(0),  -- RM / FM / SM etc.
    CONSTRAINT UQ_RoleGroup UNIQUE (CompanyId, Code)
);
GO
CREATE TABLE cfg.Role
(
    RoleId      INT IDENTITY(1,1) CONSTRAINT PK_Role PRIMARY KEY,
    CompanyId   INT NOT NULL CONSTRAINT FK_Role_Company REFERENCES cfg.Company(CompanyId),
    RoleGroupId INT NOT NULL CONSTRAINT FK_Role_RoleGroup REFERENCES cfg.RoleGroup(RoleGroupId),
    Code        VARCHAR(30)  NOT NULL,
    Name        NVARCHAR(100) NOT NULL,
    CONSTRAINT UQ_Role UNIQUE (CompanyId, Code)
);
GO

/*----------------------------------------------- Brand family & Product ---------*/
-- A "focused brand" in the policy is often a *family* of SKUs
-- (e.g. "Duvel Plus & Duvel Plus XR Range", "Prelin 50 & 100mg").
-- BrandFamily groups the SKUs; Product is the individual SKU.
IF OBJECT_ID('cfg.Product')     IS NOT NULL DROP TABLE cfg.Product;
IF OBJECT_ID('cfg.BrandFamily') IS NOT NULL DROP TABLE cfg.BrandFamily;
GO
CREATE TABLE cfg.BrandFamily
(
    BrandFamilyId  INT IDENTITY(1,1) CONSTRAINT PK_BrandFamily PRIMARY KEY,
    BusinessUnitId INT NOT NULL CONSTRAINT FK_BrandFamily_BU REFERENCES cfg.BusinessUnit(BusinessUnitId),
    Code           VARCHAR(40)  NOT NULL,
    Name           NVARCHAR(150) NOT NULL,
    IsFocused      BIT NOT NULL CONSTRAINT DF_BrandFamily_Focused DEFAULT(0),
    CONSTRAINT UQ_BrandFamily UNIQUE (BusinessUnitId, Code)
);
GO
CREATE TABLE cfg.Product
(
    ProductId      INT IDENTITY(1,1) CONSTRAINT PK_Product PRIMARY KEY,
    BusinessUnitId INT NOT NULL CONSTRAINT FK_Product_BU REFERENCES cfg.BusinessUnit(BusinessUnitId),
    BrandFamilyId  INT NULL     CONSTRAINT FK_Product_BrandFamily REFERENCES cfg.BrandFamily(BrandFamilyId),
    Code           VARCHAR(50)  NOT NULL,
    Name           NVARCHAR(200) NOT NULL,
    IsFocusedBrand BIT NOT NULL CONSTRAINT DF_Product_Focused DEFAULT(0),
    IsNewLaunch    BIT NOT NULL CONSTRAINT DF_Product_NewLaunch DEFAULT(0), -- excluded from portfolio
    IsActive       BIT NOT NULL CONSTRAINT DF_Product_IsActive DEFAULT(1),
    CONSTRAINT UQ_Product UNIQUE (BusinessUnitId, Code)
);
GO

/*------------------------------------------------- Policy & Version -------------*/
-- PolicyType drives which engine evaluates it:
--   'QuarterlyValue'   -> MDL quarterly (fixed-amount slab by achievement band)
--   'PerformanceBonus' -> MDM D&C      (per-unit per-pack slab x achievement bonus)
--   'MonthlyPerPack'   -> MDL Knights monthly (per-pack per-product)
-- Every policy is versioned; only one version is Active for a given date range.
IF OBJECT_ID('cfg.PolicyVersion') IS NOT NULL DROP TABLE cfg.PolicyVersion;
IF OBJECT_ID('cfg.Policy')        IS NOT NULL DROP TABLE cfg.Policy;
GO
CREATE TABLE cfg.Policy
(
    PolicyId       INT IDENTITY(1,1) CONSTRAINT PK_Policy PRIMARY KEY,
    CompanyId      INT NOT NULL CONSTRAINT FK_Policy_Company REFERENCES cfg.Company(CompanyId),
    BusinessUnitId INT NULL     CONSTRAINT FK_Policy_BU REFERENCES cfg.BusinessUnit(BusinessUnitId),
    Code           VARCHAR(50)  NOT NULL,
    Name           NVARCHAR(200) NOT NULL,
    PolicyType     VARCHAR(30)  NOT NULL,   -- see note above
    Frequency      VARCHAR(20)  NOT NULL,   -- 'Quarterly' | 'Monthly'
    IsActive       BIT NOT NULL CONSTRAINT DF_Policy_IsActive DEFAULT(1),
    CONSTRAINT UQ_Policy UNIQUE (CompanyId, Code)
);
GO
CREATE TABLE cfg.PolicyVersion
(
    PolicyVersionId INT IDENTITY(1,1) CONSTRAINT PK_PolicyVersion PRIMARY KEY,
    PolicyId        INT NOT NULL CONSTRAINT FK_PV_Policy REFERENCES cfg.Policy(PolicyId),
    VersionNo       INT NOT NULL,
    EffectiveFrom   DATE NOT NULL,
    EffectiveTo     DATE NULL,
    Status          VARCHAR(20) NOT NULL CONSTRAINT DF_PV_Status DEFAULT('Draft'), -- Draft/Approved/Active/Archived
    ApprovedBy      NVARCHAR(100) NULL,
    ApprovedAt      DATETIME2(0) NULL,
    Notes           NVARCHAR(500) NULL,
    CreatedBy       NVARCHAR(100) NOT NULL CONSTRAINT DF_PV_CreatedBy DEFAULT(SUSER_SNAME()),
    CreatedAt       DATETIME2(0) NOT NULL CONSTRAINT DF_PV_CreatedAt DEFAULT(SYSUTCDATETIME()),
    CONSTRAINT UQ_PolicyVersion UNIQUE (PolicyId, VersionNo)
);
GO

/*----------------------------------------------------------- Period -------------*/
-- A calculation always runs for one Period (Q1-2026, Feb-2026, ...).
-- FollowUp(Start/End) support the MDL "observation month" clause.
IF OBJECT_ID('cfg.Period') IS NOT NULL DROP TABLE cfg.Period;
GO
CREATE TABLE cfg.Period
(
    PeriodId    INT IDENTITY(1,1) CONSTRAINT PK_Period PRIMARY KEY,
    CompanyId   INT NOT NULL CONSTRAINT FK_Period_Company REFERENCES cfg.Company(CompanyId),
    PeriodType  VARCHAR(20) NOT NULL,          -- 'Quarter' | 'Month'
    Code        VARCHAR(30) NOT NULL,          -- 'Q1-2026'
    Name        NVARCHAR(100) NOT NULL,
    StartDate   DATE NOT NULL,
    EndDate     DATE NOT NULL,
    FollowUpMonthStart DATE NULL,
    FollowUpMonthEnd   DATE NULL,
    CONSTRAINT UQ_Period UNIQUE (CompanyId, Code)
);
GO

PRINT '01_schema_core.sql applied.';
GO
