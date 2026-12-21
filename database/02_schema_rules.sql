/*====================================================================================
  02_schema_rules.sql   -   The configurable rule / slab model  (the "policy builder")
  ------------------------------------------------------------------------------------
  This is the heart of the dynamic engine. Instead of hard-coding each company's maths,
  every amount, band, threshold and multiplier is a ROW here. Changing a policy = INSERT
  / UPDATE rows in a new PolicyVersion. The stored procedures only ever READ these tables.

  Two fundamentally different maths models are both expressed here:

   (A) MDL  - "fixed amount by achievement band"
        SlabKind='FixedAmountByAchievementBand', CalcMethod='LookupFixedAmount'
        key = (RoleGroup, QualifierKey = ALL_THREE/TWO/ONE, PortfolioAchievement band)
        output = a flat PKR amount.

   (B) MDM  - "per-unit per-pack ladder" x "achievement -> bonus %" scale
        SlabKind='PerUnitByUnitBand', CalcMethod='WholeQtyAtAchievedSlab'
        key = total Units -> per-pack PKR rate, with a special open "Top" slab.
        result is then scaled by cfg.AchievementBonusScale.

   (C) MDM brand incentives (Azolam, Triphage) - "fixed amount by value-ach range"
        SlabKind='FixedAmountByValueRange', CalcMethod='LookupFixedAmount'.
====================================================================================*/
USE IncentiveEngine;
GO

/*------------------------------------------------------ Policy component --------*/
-- A policy version is composed of one or more components. Each component is one
-- "block" of the printed policy (quantitative, qualitative, a per-pack product...).
IF OBJECT_ID('cfg.PolicyComponent') IS NOT NULL DROP TABLE cfg.PolicyComponent;
GO
CREATE TABLE cfg.PolicyComponent
(
    ComponentId     INT IDENTITY(1,1) CONSTRAINT PK_Component PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_Comp_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    Code            VARCHAR(50) NOT NULL,
    Name            NVARCHAR(200) NOT NULL,
    ComponentType   VARCHAR(40) NOT NULL,
        -- 'FixedAmountValueSlab' | 'QualitativeUCC' | 'PerPackUnitSlab'
        -- | 'BrandValueFixed'    | 'BottomLineReward'
    RoleGroupId     INT NULL CONSTRAINT FK_Comp_RoleGroup REFERENCES cfg.RoleGroup(RoleGroupId),
    ProductId       INT NULL CONSTRAINT FK_Comp_Product REFERENCES cfg.Product(ProductId),
    BrandFamilyId   INT NULL CONSTRAINT FK_Comp_Brand REFERENCES cfg.BrandFamily(BrandFamilyId),
    AchievementScaleId INT NULL,  -- FK added after AchievementBonusScale created
    SequenceNo      INT NOT NULL CONSTRAINT DF_Comp_Seq DEFAULT(1),
    IsActive        BIT NOT NULL CONSTRAINT DF_Comp_Active DEFAULT(1),
    ParamsJson      NVARCHAR(MAX) NULL,   -- free-form extensibility
    CONSTRAINT UQ_Component UNIQUE (PolicyVersionId, Code)
);
GO

/*------------------------------------------------------------- Slab set ---------*/
IF OBJECT_ID('cfg.Slab')    IS NOT NULL DROP TABLE cfg.Slab;
IF OBJECT_ID('cfg.SlabSet') IS NOT NULL DROP TABLE cfg.SlabSet;
GO
CREATE TABLE cfg.SlabSet
(
    SlabSetId       INT IDENTITY(1,1) CONSTRAINT PK_SlabSet PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_SlabSet_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    ComponentId     INT NULL CONSTRAINT FK_SlabSet_Comp REFERENCES cfg.PolicyComponent(ComponentId),
    Code            VARCHAR(80) NOT NULL,
    Name            NVARCHAR(200) NOT NULL,
    SlabKind        VARCHAR(40) NOT NULL,
        -- 'FixedAmountByAchievementBand' | 'PerUnitByUnitBand' | 'FixedAmountByValueRange'
    CalcMethod      VARCHAR(40) NOT NULL,
        -- 'LookupFixedAmount' | 'WholeQtyAtAchievedSlab' | 'CumulativeMarginal'
    MetricType      VARCHAR(40) NOT NULL,
        -- 'PortfolioAchievementPct' | 'Units' | 'BrandValueAchievementPct'
    OutputType      VARCHAR(20) NOT NULL,   -- 'Amount' | 'PerPackRate'
    Notes           NVARCHAR(400) NULL,
    CONSTRAINT UQ_SlabSet UNIQUE (PolicyVersionId, Code)
);
GO
CREATE TABLE cfg.Slab
(
    SlabId          INT IDENTITY(1,1) CONSTRAINT PK_Slab PRIMARY KEY,
    SlabSetId       INT NOT NULL CONSTRAINT FK_Slab_SlabSet REFERENCES cfg.SlabSet(SlabSetId),
    QualifierKey    VARCHAR(20) NULL,       -- 'ALL_THREE' | 'TWO' | 'ONE' (MDL); NULL otherwise
    SlabNo          INT NOT NULL,
    LowerBound      DECIMAL(18,4) NOT NULL, -- in metric units (pct*1, or units)
    UpperBound      DECIMAL(18,4) NULL,     -- NULL = open ended (top slab)
    IsTopSlab       BIT NOT NULL CONSTRAINT DF_Slab_Top DEFAULT(0),
    OutputValue     DECIMAL(18,4) NOT NULL, -- Amount (PKR) or PerPackRate (PKR/pack)
    TopBaseThreshold DECIMAL(18,4) NULL,    -- for top per-pack slab: "units on top of N"
    Label           NVARCHAR(60) NULL,      -- '95%-99%', '106% & Above', ...
    CONSTRAINT UQ_Slab UNIQUE (SlabSetId, QualifierKey, SlabNo)
);
GO
CREATE INDEX IX_Slab_Lookup ON cfg.Slab(SlabSetId, QualifierKey, LowerBound);
GO

/*------------------------------------------ Achievement -> Bonus % scale (MDM) --*/
IF OBJECT_ID('cfg.AchievementBonusPoint') IS NOT NULL DROP TABLE cfg.AchievementBonusPoint;
IF OBJECT_ID('cfg.AchievementBonusScale') IS NOT NULL DROP TABLE cfg.AchievementBonusScale;
GO
CREATE TABLE cfg.AchievementBonusScale
(
    ScaleId         INT IDENTITY(1,1) CONSTRAINT PK_AchScale PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_AchScale_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    Code            VARCHAR(50) NOT NULL,
    Name            NVARCHAR(150) NOT NULL,
    CapBonusPct     DECIMAL(9,4) NULL,  -- optional overall cap (e.g. 140 "PB")
    CONSTRAINT UQ_AchScale UNIQUE (PolicyVersionId, Code)
);
GO
CREATE TABLE cfg.AchievementBonusPoint
(
    PointId         INT IDENTITY(1,1) CONSTRAINT PK_AchPoint PRIMARY KEY,
    ScaleId         INT NOT NULL CONSTRAINT FK_AchPoint_Scale REFERENCES cfg.AchievementBonusScale(ScaleId),
    AchievementPct  DECIMAL(9,2) NOT NULL,
    BonusPct        DECIMAL(9,2) NOT NULL,
    CONSTRAINT UQ_AchPoint UNIQUE (ScaleId, AchievementPct)
);
GO
-- deferred FK from component to scale
ALTER TABLE cfg.PolicyComponent
    ADD CONSTRAINT FK_Comp_AchScale FOREIGN KEY (AchievementScaleId)
        REFERENCES cfg.AchievementBonusScale(ScaleId);
GO

/*----------------------------------------------- Generic business-rule rows -----*/
-- Eligibility gates, disqualifications, observation-month, discount caps, growth
-- gates, UCC gates -- all expressed as declarative rows the engine evaluates.
IF OBJECT_ID('cfg.RuleDef') IS NOT NULL DROP TABLE cfg.RuleDef;
GO
CREATE TABLE cfg.RuleDef
(
    RuleId          INT IDENTITY(1,1) CONSTRAINT PK_RuleDef PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_Rule_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    ComponentId     INT NULL CONSTRAINT FK_Rule_Comp REFERENCES cfg.PolicyComponent(ComponentId),
    RuleType        VARCHAR(40) NOT NULL,
        -- 'Eligibility' | 'Disqualification' | 'ObservationMonth'
        -- | 'QualitativeGate' | 'DiscountCap' | 'GrowthGate'
    RuleScope       VARCHAR(30) NOT NULL,   -- 'Portfolio'|'FocusedBrand'|'Brand'|'Employee'
    MetricCode      VARCHAR(60) NOT NULL,   -- 'PortfolioValueAchPct','DiscountPct','UccGolm',...
    Operator        VARCHAR(10) NOT NULL,   -- '>=','<=','>','<','=','!='
    ThresholdNumeric DECIMAL(18,4) NULL,
    ThresholdText   NVARCHAR(100) NULL,
    Effect          VARCHAR(30) NOT NULL,
        -- 'GateContinue' (must pass to earn) | 'DisqualifyAll' | 'DisqualifyComponent'
    SequenceNo      INT NOT NULL CONSTRAINT DF_Rule_Seq DEFAULT(1),
    Description     NVARCHAR(300) NULL,
    ParamsJson      NVARCHAR(MAX) NULL
);
GO

/*---------------------------------------------- Multipliers (supervisor logic) --*/
-- MDL : supervisor managing two teams -> value incentive split equally (factor 0.5).
-- MDM : RM single team 1.5x of MIE offer ; RM two teams 0.825x ; per-pack divided
--       by number of MIEs reporting.
IF OBJECT_ID('cfg.Multiplier') IS NOT NULL DROP TABLE cfg.Multiplier;
GO
CREATE TABLE cfg.Multiplier
(
    MultiplierId    INT IDENTITY(1,1) CONSTRAINT PK_Multiplier PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_Mult_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    Code            VARCHAR(50) NOT NULL,
    Name            NVARCHAR(150) NOT NULL,
    AppliesToRoleGroupId INT NULL CONSTRAINT FK_Mult_RoleGroup REFERENCES cfg.RoleGroup(RoleGroupId),
    Condition       VARCHAR(40) NOT NULL,   -- 'ManagesOneTeam' | 'ManagesTwoTeams' | 'Always'
    Factor          DECIMAL(9,4) NOT NULL,  -- 1.5000, 0.8250, 0.5000 ...
    DivideByReportingCount BIT NOT NULL CONSTRAINT DF_Mult_Divide DEFAULT(0),
    ComponentTypeFilter VARCHAR(40) NULL,   -- limit to 'PerPackUnitSlab' etc. NULL = all
    CONSTRAINT UQ_Multiplier UNIQUE (PolicyVersionId, Code)
);
GO

/*------------------------------- Which brands count toward the ALL/TWO/ONE tier -*/
-- For MDL the quant/qual tier (ALL_THREE / TWO / ONE) is decided by how many focused
-- brand families individually clear a threshold (95% value, or 15% UCC GOLQ).
IF OBJECT_ID('cfg.FocusedBrandQualifier') IS NOT NULL DROP TABLE cfg.FocusedBrandQualifier;
GO
CREATE TABLE cfg.FocusedBrandQualifier
(
    QualifierId     INT IDENTITY(1,1) CONSTRAINT PK_FBQ PRIMARY KEY,
    ComponentId     INT NOT NULL CONSTRAINT FK_FBQ_Comp REFERENCES cfg.PolicyComponent(ComponentId),
    BrandFamilyId   INT NOT NULL CONSTRAINT FK_FBQ_Brand REFERENCES cfg.BrandFamily(BrandFamilyId),
    ThresholdMetric VARCHAR(40) NOT NULL,   -- 'BrandValueAchPct' | 'UccGolqPct'
    ThresholdValue  DECIMAL(9,2) NOT NULL,  -- 95 or 15
    CONSTRAINT UQ_FBQ UNIQUE (ComponentId, BrandFamilyId)
);
GO

PRINT '02_schema_rules.sql applied.';
GO
