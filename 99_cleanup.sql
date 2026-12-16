-- =============================================================================
-- SNOWFLAKE TEARDOWN — SYDNEY FITCLUB ONLY
-- =============================================================================
USE ROLE ACCOUNTADMIN;

-- 1. Drop Sydney FitClub Database (cascades to RAW, CLEAN, MARTS, Dynamic Tables, RLS Policy & Serverless Task)
DROP DATABASE IF EXISTS SYD_FITCLUB_DB;

-- 2. Drop Sydney FitClub Compute, Resource Monitor & GCS Storage Integration
DROP WAREHOUSE IF EXISTS FITCLUB_WH;
DROP RESOURCE MONITOR IF EXISTS FITCLUB_RM;
DROP STORAGE INTEGRATION IF EXISTS GCS_FITCLUB_INT;

-- 3. Drop Sydney FitClub Custom Roles
DROP ROLE IF EXISTS BONDI_MANAGER_ROLE;
DROP ROLE IF EXISTS SURRY_HILLS_MANAGER_ROLE;
DROP ROLE IF EXISTS FITCLUB_DE_ROLE;

-- 4. Verify all Sydney FitClub objects are deleted (all 4 queries should return 0 rows)
SHOW DATABASES LIKE 'SYD_FITCLUB_DB';
SHOW WAREHOUSES LIKE 'FITCLUB_WH';
SHOW STORAGE INTEGRATIONS LIKE 'GCS_FITCLUB_INT';
SHOW ROLES WHERE "name" IN ('FITCLUB_DE_ROLE', 'BONDI_MANAGER_ROLE', 'SURRY_HILLS_MANAGER_ROLE');
