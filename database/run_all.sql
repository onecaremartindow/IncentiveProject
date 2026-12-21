/*====================================================================================
  run_all.sql  -  Executes the full build in order.
  ------------------------------------------------------------------------------------
  Requires SQLCMD mode:
     * SSMS:   Query menu -> "SQLCMD Mode", then Execute.
     * CLI :   sqlcmd -S <server> -d master -E -i run_all.sql
  (If you prefer, just open and run 00..07 individually in order.)
====================================================================================*/
:on error exit
:r 00_create_database.sql
:r 01_schema_core.sql
:r 02_schema_rules.sql
:r 03_schema_execution_audit.sql
:r 04_seed_mdl.sql
:r 05_seed_mdm.sql
:r 06_engine_functions_procs.sql
:r 07_demo_examples.sql
:r 08_mdl_engine_v2.sql
:r 09_seed_mdl_bh1_real.sql
:r 10_ucc_schema_and_data.sql
:r 11_mdl_engine_v3.sql
:r 12_seed_mdl_knights.sql
:r 13_seed_knights_data.sql
:r 14_knights_engine.sql
:r 15_auth_users.sql
:r 16_ag2_engine.sql
:r 17_seed_ag2.sql
PRINT '==== Full build + demo + BH-1 real load (dynamic UCC) + Knights monthly policy + engine/data + login accounts + AG2 product-wise monthly policy/data completed. ====';
GO
