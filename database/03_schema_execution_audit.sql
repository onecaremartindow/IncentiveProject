/*====================================================================================
  03_schema_execution_audit.sql  -  Execution input, results and audit trail
  ------------------------------------------------------------------------------------
  calc.*  : employees, the sales facts that feed a calculation, the runs, and the
            per-employee / per-line results.
  audit.* : configuration change history + a step-by-step execution log so every
            paid number can be explained after the fact.
====================================================================================*/
USE IncentiveEngine;
GO

/*----------------------------------------------------------- Employee -----------*/
IF OBJECT_ID('calc.Employee') IS NOT NULL DROP TABLE calc.Employee;
GO
CREATE TABLE calc.Employee
(
    EmployeeId          INT IDENTITY(1,1) CONSTRAINT PK_Employee PRIMARY KEY,
    CompanyId           INT NOT NULL CONSTRAINT FK_Emp_Company REFERENCES cfg.Company(CompanyId),
    Code                VARCHAR(30) NOT NULL,
    Name                NVARCHAR(150) NOT NULL,
    RoleId              INT NOT NULL CONSTRAINT FK_Emp_Role REFERENCES cfg.Role(RoleId),
    PrimaryBusinessUnitId INT NOT NULL CONSTRAINT FK_Emp_BU REFERENCES cfg.BusinessUnit(BusinessUnitId),
    ManagesTwoTeams     BIT NOT NULL CONSTRAINT DF_Emp_TwoTeams DEFAULT(0),
    ReportingMieCount   INT NULL,            -- for RM per-pack division
    JoinDate            DATE NULL,
    LeftDate            DATE NULL,           -- disqualification: left during quarter
    IsActive            BIT NOT NULL CONSTRAINT DF_Emp_Active DEFAULT(1),
    CONSTRAINT UQ_Employee UNIQUE (CompanyId, Code)
);
GO

/*----------------------------------------------- Sales facts (engine input) -----*/
-- One row per employee x product x period. Everything the rules need is here so the
-- engine is a pure function of configuration + these facts.
IF OBJECT_ID('calc.SalesActual') IS NOT NULL DROP TABLE calc.SalesActual;
GO
CREATE TABLE calc.SalesActual
(
    SalesActualId   BIGINT IDENTITY(1,1) CONSTRAINT PK_SalesActual PRIMARY KEY,
    PeriodId        INT NOT NULL CONSTRAINT FK_SA_Period REFERENCES cfg.Period(PeriodId),
    EmployeeId      INT NOT NULL CONSTRAINT FK_SA_Emp REFERENCES calc.Employee(EmployeeId),
    ProductId       INT NOT NULL CONSTRAINT FK_SA_Product REFERENCES cfg.Product(ProductId),
    TargetValue     DECIMAL(18,2) NOT NULL CONSTRAINT DF_SA_TgtVal DEFAULT(0),
    ActualValue     DECIMAL(18,2) NOT NULL CONSTRAINT DF_SA_ActVal DEFAULT(0),
    TargetUnits     DECIMAL(18,2) NOT NULL CONSTRAINT DF_SA_TgtUnit DEFAULT(0),
    ActualUnits     DECIMAL(18,2) NOT NULL CONSTRAINT DF_SA_ActUnit DEFAULT(0),
    DiscountPct     DECIMAL(9,4) NOT NULL CONSTRAINT DF_SA_Disc DEFAULT(0),
    IsInstituteSale BIT NOT NULL CONSTRAINT DF_SA_Inst DEFAULT(0),
    -- Observation month (MDL): follow-up month sales vs previous quarter avg monthly.
    PrevQtrAvgMonthlyValue DECIMAL(18,2) NULL,
    FollowUpMonthValue     DECIMAL(18,2) NULL,
    -- Qualitative (MDL UCC): GOLM = growth over last month, GOLQ = growth over last qtr.
    HasPositiveGolmAllMonths BIT NULL,
    UccGolqPct      DECIMAL(9,2) NULL,
    -- Growth gate (MDM team B/C): positive growth over last quarter (unit-wise).
    PrevQtrUnits    DECIMAL(18,2) NULL,
    CreatedAt       DATETIME2(0) NOT NULL CONSTRAINT DF_SA_Created DEFAULT(SYSUTCDATETIME())
);
GO
CREATE INDEX IX_SalesActual_Emp ON calc.SalesActual(PeriodId, EmployeeId, ProductId);
GO

/*------------------------------------------------------------ Execution run -----*/
IF OBJECT_ID('calc.CalculationResultDetail') IS NOT NULL DROP TABLE calc.CalculationResultDetail;
IF OBJECT_ID('calc.CalculationResult')       IS NOT NULL DROP TABLE calc.CalculationResult;
IF OBJECT_ID('calc.ExecutionRun')            IS NOT NULL DROP TABLE calc.ExecutionRun;
GO
CREATE TABLE calc.ExecutionRun
(
    RunId           INT IDENTITY(1,1) CONSTRAINT PK_Run PRIMARY KEY,
    PolicyVersionId INT NOT NULL CONSTRAINT FK_Run_PV REFERENCES cfg.PolicyVersion(PolicyVersionId),
    PeriodId        INT NOT NULL CONSTRAINT FK_Run_Period REFERENCES cfg.Period(PeriodId),
    CompanyId       INT NOT NULL CONSTRAINT FK_Run_Company REFERENCES cfg.Company(CompanyId),
    RunBy           NVARCHAR(100) NOT NULL CONSTRAINT DF_Run_By DEFAULT(SUSER_SNAME()),
    RunAt           DATETIME2(0) NOT NULL CONSTRAINT DF_Run_At DEFAULT(SYSUTCDATETIME()),
    Status          VARCHAR(20) NOT NULL CONSTRAINT DF_Run_Status DEFAULT('Running'),
    Notes           NVARCHAR(400) NULL
);
GO
CREATE TABLE calc.CalculationResult
(
    ResultId        INT IDENTITY(1,1) CONSTRAINT PK_Result PRIMARY KEY,
    RunId           INT NOT NULL CONSTRAINT FK_Res_Run REFERENCES calc.ExecutionRun(RunId),
    EmployeeId      INT NOT NULL CONSTRAINT FK_Res_Emp REFERENCES calc.Employee(EmployeeId),
    IsEligible      BIT NOT NULL,
    IneligibleReason NVARCHAR(300) NULL,
    PortfolioAchievementPct DECIMAL(9,2) NULL,
    FocusedBrandQualifier   VARCHAR(20) NULL,  -- ALL_THREE/TWO/ONE/NONE
    QuantIncentive  DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Quant DEFAULT(0),
    QualIncentive   DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Qual DEFAULT(0),
    PerPackIncentive DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_PerPack DEFAULT(0),
    BrandIncentive  DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Brand DEFAULT(0),
    OtherIncentive  DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Other DEFAULT(0),
    TotalIncentive  DECIMAL(18,2) NOT NULL CONSTRAINT DF_Res_Total DEFAULT(0),
    CreatedAt       DATETIME2(0) NOT NULL CONSTRAINT DF_Res_Created DEFAULT(SYSUTCDATETIME()),
    CONSTRAINT UQ_Result UNIQUE (RunId, EmployeeId)
);
GO
CREATE TABLE calc.CalculationResultDetail
(
    DetailId        BIGINT IDENTITY(1,1) CONSTRAINT PK_ResultDetail PRIMARY KEY,
    ResultId        INT NOT NULL CONSTRAINT FK_Det_Res REFERENCES calc.CalculationResult(ResultId),
    ComponentId     INT NULL CONSTRAINT FK_Det_Comp REFERENCES cfg.PolicyComponent(ComponentId),
    ProductId       INT NULL CONSTRAINT FK_Det_Product REFERENCES cfg.Product(ProductId),
    LineType        VARCHAR(40) NOT NULL,     -- 'Quant','Qual','PerPack','Brand','BottomLine'
    MetricValue     DECIMAL(18,4) NULL,       -- achievement% or units that drove the line
    SlabNo          INT NULL,
    SlabLabel       NVARCHAR(80) NULL,
    BaseAmount      DECIMAL(18,2) NOT NULL CONSTRAINT DF_Det_Base DEFAULT(0),
    MultiplierApplied DECIMAL(9,4) NOT NULL CONSTRAINT DF_Det_Mult DEFAULT(1),
    LineAmount      DECIMAL(18,2) NOT NULL CONSTRAINT DF_Det_Line DEFAULT(0),
    Notes           NVARCHAR(400) NULL
);
GO

/*-------------------------------------------------------- Audit / history -------*/
IF OBJECT_ID('audit.ConfigHistory') IS NOT NULL DROP TABLE audit.ConfigHistory;
GO
CREATE TABLE audit.ConfigHistory
(
    HistoryId       BIGINT IDENTITY(1,1) CONSTRAINT PK_ConfigHistory PRIMARY KEY,
    EntityType      VARCHAR(60) NOT NULL,     -- 'Slab','RuleDef','PolicyVersion',...
    EntityId        INT NULL,
    Action          VARCHAR(20) NOT NULL,     -- 'Insert','Update','Delete','Approve'
    ChangedBy       NVARCHAR(100) NOT NULL CONSTRAINT DF_CH_By DEFAULT(SUSER_SNAME()),
    ChangedAt       DATETIME2(0) NOT NULL CONSTRAINT DF_CH_At DEFAULT(SYSUTCDATETIME()),
    OldValueJson    NVARCHAR(MAX) NULL,
    NewValueJson    NVARCHAR(MAX) NULL
);
GO
IF OBJECT_ID('audit.ExecutionLog') IS NOT NULL DROP TABLE audit.ExecutionLog;
GO
CREATE TABLE audit.ExecutionLog
(
    LogId       BIGINT IDENTITY(1,1) CONSTRAINT PK_ExecLog PRIMARY KEY,
    RunId       INT NULL CONSTRAINT FK_Log_Run REFERENCES calc.ExecutionRun(RunId),
    ResultId    INT NULL CONSTRAINT FK_Log_Res REFERENCES calc.CalculationResult(ResultId),
    LogLevel    VARCHAR(10) NOT NULL CONSTRAINT DF_Log_Level DEFAULT('INFO'),
    StepCode    VARCHAR(40) NULL,
    Message     NVARCHAR(500) NOT NULL,
    CreatedAt   DATETIME2(3) NOT NULL CONSTRAINT DF_Log_At DEFAULT(SYSUTCDATETIME())
);
GO

PRINT '03_schema_execution_audit.sql applied.';
GO
