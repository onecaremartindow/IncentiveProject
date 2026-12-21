/*====================================================================================
  07_demo_examples.sql  -  Worked end-to-end examples for MDL and MDM
  ------------------------------------------------------------------------------------
  Loads sales facts for a handful of employees, runs each company's policy through the
  engine, and prints the results, the line-by-line breakdown, and the execution log.
  Expected totals are noted in comments so you can confirm the engine is correct.
  Safe to re-run (sales for the demo employees/periods are cleared first).
====================================================================================*/
USE IncentiveEngine;
SET NOCOUNT ON;
GO

DECLARE @MDL INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDL');
DECLARE @MDM INT = (SELECT CompanyId FROM cfg.Company WHERE Code='MDM');
DECLARE @perMDL INT = (SELECT PeriodId FROM cfg.Period WHERE CompanyId=@MDL AND Code='Q1-2026');
DECLARE @perMDM INT = (SELECT PeriodId FROM cfg.Period WHERE CompanyId=@MDM AND Code='Q2-2026');
DECLARE @pvMDL INT = (SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code='MDL-QTR-2026' AND pv.VersionNo=1);
DECLARE @pvMDM INT = (SELECT pv.PolicyVersionId FROM cfg.PolicyVersion pv JOIN cfg.Policy p ON p.PolicyId=pv.PolicyId WHERE p.Code='MDM-PB-2026' AND pv.VersionNo=1);

/* clear prior demo sales for idempotency */
DELETE sa FROM calc.SalesActual sa JOIN calc.Employee e ON e.EmployeeId=sa.EmployeeId
WHERE e.CompanyId IN (@MDL,@MDM);

/*================================= MDL sales facts ===============================*/
-- columns: EmpCode, ProdCode, Tgt, Act, PrevQtrAvg, FollowUp, Golm(1/0), GolqPct
DECLARE @mdlSales TABLE (EmpCode VARCHAR(30), ProdCode VARCHAR(50),
    Tgt DECIMAL(18,2), Act DECIMAL(18,2), PrevAvg DECIMAL(18,2) NULL,
    FollowUp DECIMAL(18,2) NULL, Golm BIT NULL, Golq DECIMAL(9,2) NULL);
INSERT INTO @mdlSales VALUES
-- FM, BH-1  -> portfolio 102% (band 101-105), ALL_THREE  => quant 125,000 + qual 75,000 = 200,000
 ('MDL-FM-001','DUVEL-SKU',   100000,100000, 30000,29000,1,20),
 ('MDL-FM-001','DOWTOR-SKU',  100000, 98000, 30000,29000,1,20),
 ('MDL-FM-001','PRELIN_L-SKU',100000, 96000, 30000,28000,1,20),
 ('MDL-FM-001','BH1-PORT1',   100000,110000, NULL,NULL,NULL,NULL),
 ('MDL-FM-001','BH1-PORT2',   100000,106000, NULL,NULL,NULL,NULL),
 ('MDL-FM-001','BH1-NEW1',     50000, 10000, NULL,NULL,NULL,NULL),   -- new launch, excluded
-- SM, BH-1, manages TWO teams -> ALL_THREE band3 x0.5 => quant 75,000 + qual 50,000 = 125,000
 ('MDL-SM-002','DUVEL-SKU',   100000,100000, 30000,29000,1,20),
 ('MDL-SM-002','DOWTOR-SKU',  100000, 98000, 30000,29000,1,20),
 ('MDL-SM-002','PRELIN_L-SKU',100000, 96000, 30000,28000,1,20),
 ('MDL-SM-002','BH1-PORT1',   100000,110000, NULL,NULL,NULL,NULL),
 ('MDL-SM-002','BH1-PORT2',   100000,106000, NULL,NULL,NULL,NULL),
-- TM, BH-2 -> portfolio 97.2% (band 95-99), TWO => quant 25,000 + qual 7,500 = 32,500
 ('MDL-TM-001','EMPATOR-SKU', 100000, 97000, 30000,29000,1,18),
 ('MDL-TM-001','ROSWIN-SKU',  100000, 99000, 30000,29000,1,16),
 ('MDL-TM-001','PRELIN_H-SKU',100000, 90000, 30000,28000,1,10),
 ('MDL-TM-001','BH2-PORT1',   100000,100000, NULL,NULL,NULL,NULL),
 ('MDL-TM-001','BH2-PORT2',   100000,100000, NULL,NULL,NULL,NULL);

INSERT INTO calc.SalesActual (PeriodId, EmployeeId, ProductId, TargetValue, ActualValue,
        PrevQtrAvgMonthlyValue, FollowUpMonthValue, HasPositiveGolmAllMonths, UccGolqPct)
SELECT @perMDL, e.EmployeeId, p.ProductId, m.Tgt, m.Act, m.PrevAvg, m.FollowUp, m.Golm, m.Golq
FROM @mdlSales m
JOIN calc.Employee e ON e.Code=m.EmpCode AND e.CompanyId=@MDL
JOIN cfg.Product   p ON p.Code=m.ProdCode AND p.BusinessUnitId=e.PrimaryBusinessUnitId;

/*================================= MDM sales facts ===============================*/
-- columns: EmpCode, ProdCode, Units, Tgt, Act, PrevQtrUnits
DECLARE @mdmSales TABLE (EmpCode VARCHAR(30), ProdCode VARCHAR(20),
    Units DECIMAL(18,2), Tgt DECIMAL(18,2), Act DECIMAL(18,2), PrevUnits DECIMAL(18,2) NULL);
INSERT INTO @mdmSales VALUES
-- MIE, one team. per-pack 62,400 + 36,400 + 62,500 + 113,400 = 274,700
--                brand (Azolam 6,000 + Triphage 15,000) = 21,000 ; bottom-line 40,000 => TOTAL 335,700
 ('MDM-MIE-001','GXR750',    6000,1000000,1030000,5000),   -- slab4 @10 =60,000 ; ach103% x104% =62,400
 ('MDM-MIE-001','GXR500',    4000, 600000, 582000,3500),   -- slab4 @13 =52,000 ; ach97%  x70%  =36,400
 ('MDM-MIE-001','GXR1000',   2500, 800000, 800000,2000),   -- slab4 @25 =62,500 ; ach100% x100% =62,500
 ('MDM-MIE-001','SITA50500', 3000, 500000, 530000,2500),   -- slab4 @35 =105,000; ach106% x108% =113,400
 ('MDM-MIE-001','AZOLAM1',    500, 200000, 212000, 400),   -- brand ach106% => 6,000
 ('MDM-MIE-001','TRIPHAGEXR', 300, 100000, 102000, 250),   -- brand ach102%, value>=64K => 15,000
-- RM, TWO teams, 4 MIEs reporting -> per-pack x0.825 / 4
--   GXR750 20,000u top =295,000 x106% =312,700 x0.825/4 =64,494.38
--   GXR1000 8,000u top =260,000 x100% =260,000 x0.825/4 =53,625.00  => per-pack 118,119.38 (+bottom-line 40,000)
 ('MDM-RM-001','GXR750',    20000,3000000,3150000,15000),
 ('MDM-RM-001','GXR1000',    8000,2000000,2000000, 6000);

INSERT INTO calc.SalesActual (PeriodId, EmployeeId, ProductId, ActualUnits, TargetValue, ActualValue, PrevQtrUnits)
SELECT @perMDM, e.EmployeeId, p.ProductId, d.Units, d.Tgt, d.Act, d.PrevUnits
FROM @mdmSales d
JOIN calc.Employee e ON e.Code=d.EmpCode AND e.CompanyId=@MDM
JOIN cfg.Product   p ON p.Code=d.ProdCode AND p.BusinessUnitId=e.PrimaryBusinessUnitId;

/*===================================== RUN =======================================*/
DECLARE @runMDL INT, @runMDM INT;
EXEC calc.usp_RunPolicy @PolicyVersionId=@pvMDL, @PeriodId=@perMDL, @RunId=@runMDL OUTPUT;
EXEC calc.usp_RunPolicy @PolicyVersionId=@pvMDM, @PeriodId=@perMDM, @RunId=@runMDM OUTPUT;

PRINT CONCAT('MDL run id = ', @runMDL, '   |   MDM run id = ', @runMDM);

/*================================== RESULTS =======================================*/
PRINT '';  PRINT '================ RESULT SUMMARY ================';
SELECT co.Code AS Company, e.Code AS Emp, e.Name,
       r.IsEligible, r.PortfolioAchievementPct AS [Port%], r.FocusedBrandQualifier AS Tier,
       r.QuantIncentive AS Quant, r.QualIncentive AS Qual,
       r.PerPackIncentive AS PerPack, r.BrandIncentive AS Brand, r.OtherIncentive AS BottomLine,
       r.TotalIncentive AS TOTAL, r.IneligibleReason
FROM calc.CalculationResult r
JOIN calc.ExecutionRun run ON run.RunId=r.RunId
JOIN cfg.Company co ON co.CompanyId=run.CompanyId
JOIN calc.Employee e ON e.EmployeeId=r.EmployeeId
WHERE run.RunId IN (@runMDL,@runMDM)
ORDER BY co.Code, e.Code;

PRINT '';  PRINT '================ LINE BREAKDOWN ================';
SELECT co.Code AS Company, e.Code AS Emp, d.LineType, ISNULL(p.Name,c.Name) AS Item,
       d.MetricValue AS Metric, d.SlabLabel, d.BaseAmount, d.MultiplierApplied AS Mult,
       d.LineAmount, d.Notes
FROM calc.CalculationResultDetail d
JOIN calc.CalculationResult r ON r.ResultId=d.ResultId
JOIN calc.ExecutionRun run ON run.RunId=r.RunId
JOIN cfg.Company co ON co.CompanyId=run.CompanyId
JOIN calc.Employee e ON e.EmployeeId=r.EmployeeId
LEFT JOIN cfg.Product p ON p.ProductId=d.ProductId
LEFT JOIN cfg.PolicyComponent c ON c.ComponentId=d.ComponentId
WHERE run.RunId IN (@runMDL,@runMDM)
ORDER BY co.Code, e.Code, d.DetailId;

PRINT '';  PRINT '================ EXECUTION LOG (tail) ================';
SELECT l.CreatedAt, l.LogLevel, l.StepCode, l.Message
FROM audit.ExecutionLog l
WHERE l.RunId IN (@runMDL,@runMDM)
ORDER BY l.LogId;
GO
