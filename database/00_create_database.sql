/*====================================================================================
  Dynamic Incentive Policy Engine  -  00_create_database.sql
  ------------------------------------------------------------------------------------
  Creates the database and the three working schemas.

      cfg    -> configuration (companies, policies, slabs, rules)  [the "builder"]
      calc   -> execution + results (sales input, runs, results)   [the "engine"]
      audit  -> configuration history + execution logs             [traceability]

  Run order:
      00_create_database.sql
      01_schema_core.sql
      02_schema_rules.sql
      03_schema_execution_audit.sql
      04_seed_mdl.sql
      05_seed_mdm.sql
      06_engine_functions_procs.sql
      07_demo_examples.sql

  Target: SQL Server 2019+ (uses only broadly-supported T-SQL).
====================================================================================*/

IF DB_ID('IncentiveEngine') IS NULL
BEGIN
    PRINT 'Creating database IncentiveEngine...';
    CREATE DATABASE IncentiveEngine;
END
GO

USE IncentiveEngine;
GO

IF SCHEMA_ID('cfg')   IS NULL EXEC('CREATE SCHEMA cfg');
IF SCHEMA_ID('calc')  IS NULL EXEC('CREATE SCHEMA calc');
IF SCHEMA_ID('audit') IS NULL EXEC('CREATE SCHEMA audit');
GO

PRINT 'Database and schemas ready.';
GO
