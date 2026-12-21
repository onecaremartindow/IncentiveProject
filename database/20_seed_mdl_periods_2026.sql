USE IncentiveEngine;
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @MDL INT=(SELECT CompanyId FROM cfg.Company WHERE Code='MDL');

/* Full-year 2026 MDL calendar. Periods are company-scoped; the Run Console shows
   them per policy by matching PeriodType to the policy's frequency.
   Insert only when no period of the same type already starts on that date
   (keeps the existing Q1 and May-2026 rows, avoids duplicates). Idempotent. */

DECLARE @cal TABLE(PeriodType VARCHAR(20), Code VARCHAR(30), Name NVARCHAR(200),
                   StartDate DATE, EndDate DATE, FuStart DATE, FuEnd DATE);
INSERT INTO @cal VALUES
 ('Quarter','Q1-2026',N'Quarter 1 2026','2026-01-01','2026-03-31','2026-04-01','2026-04-30'),
 ('Quarter','Q2-2026',N'Quarter 2 2026','2026-04-01','2026-06-30','2026-07-01','2026-07-31'),
 ('Quarter','Q3-2026',N'Quarter 3 2026','2026-07-01','2026-09-30','2026-10-01','2026-10-31'),
 ('Quarter','Q4-2026',N'Quarter 4 2026','2026-10-01','2026-12-31','2027-01-01','2027-01-31'),
 ('Month','2026-01',N'January 2026','2026-01-01','2026-01-31',NULL,NULL),
 ('Month','2026-02',N'February 2026','2026-02-01','2026-02-28',NULL,NULL),
 ('Month','2026-03',N'March 2026','2026-03-01','2026-03-31',NULL,NULL),
 ('Month','2026-04',N'April 2026','2026-04-01','2026-04-30',NULL,NULL),
 ('Month','2026-05',N'May 2026','2026-05-01','2026-05-31',NULL,NULL),
 ('Month','2026-06',N'June 2026','2026-06-01','2026-06-30',NULL,NULL),
 ('Month','2026-07',N'July 2026','2026-07-01','2026-07-31',NULL,NULL),
 ('Month','2026-08',N'August 2026','2026-08-01','2026-08-31',NULL,NULL),
 ('Month','2026-09',N'September 2026','2026-09-01','2026-09-30',NULL,NULL),
 ('Month','2026-10',N'October 2026','2026-10-01','2026-10-31',NULL,NULL),
 ('Month','2026-11',N'November 2026','2026-11-01','2026-11-30',NULL,NULL),
 ('Month','2026-12',N'December 2026','2026-12-01','2026-12-31',NULL,NULL);

INSERT INTO cfg.Period(CompanyId,PeriodType,Code,Name,StartDate,EndDate,FollowUpMonthStart,FollowUpMonthEnd)
SELECT @MDL,c.PeriodType,c.Code,c.Name,c.StartDate,c.EndDate,c.FuStart,c.FuEnd
FROM @cal c
WHERE NOT EXISTS (SELECT 1 FROM cfg.Period p
                  WHERE p.CompanyId=@MDL AND p.PeriodType=c.PeriodType AND p.StartDate=c.StartDate)
  AND NOT EXISTS (SELECT 1 FROM cfg.Period p WHERE p.CompanyId=@MDL AND p.Code=c.Code);

DECLARE @added INT=@@ROWCOUNT;
COMMIT;
PRINT CONCAT('Periods added: ', @added);
