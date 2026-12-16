-- =============================================================================
-- 05_RLS_AND_SERVERLESS_DQ.SQL — ROW-LEVEL SECURITY & SERVERLESS DQ AUDIT
-- =============================================================================

-- -----------------------------------------------------------------------------
-- PART 1: ROW-ACCESS POLICY (STUDIO SUBURB SECURITY)
-- -----------------------------------------------------------------------------
USE ROLE ACCOUNTADMIN;

-- 1. Create two studio manager roles & grant access to MARTS
CREATE ROLE IF NOT EXISTS BONDI_MANAGER_ROLE;
CREATE ROLE IF NOT EXISTS SURRY_HILLS_MANAGER_ROLE;

-- Connecting the Roles to SYSADMIN
GRANT ROLE BONDI_MANAGER_ROLE TO ROLE SYSADMIN;
GRANT ROLE SURRY_HILLS_MANAGER_ROLE TO ROLE SYSADMIN;

--Dynamically Building the GRANT ROLE ... TO USER Commands
SET GRANT_BONDI = 'GRANT ROLE BONDI_MANAGER_ROLE TO USER "' || CURRENT_USER() || '"';
SET GRANT_SURRY = 'GRANT ROLE SURRY_HILLS_MANAGER_ROLE TO USER "' || CURRENT_USER() || '"';
EXECUTE IMMEDIATE $GRANT_BONDI;
EXECUTE IMMEDIATE $GRANT_SURRY;

GRANT USAGE ON WAREHOUSE FITCLUB_WH TO ROLE BONDI_MANAGER_ROLE;
GRANT USAGE ON WAREHOUSE FITCLUB_WH TO ROLE SURRY_HILLS_MANAGER_ROLE;

GRANT USAGE ON DATABASE SYD_FITCLUB_DB TO ROLE BONDI_MANAGER_ROLE;
GRANT USAGE ON DATABASE SYD_FITCLUB_DB TO ROLE SURRY_HILLS_MANAGER_ROLE;

GRANT USAGE ON SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE BONDI_MANAGER_ROLE;
GRANT USAGE ON SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE SURRY_HILLS_MANAGER_ROLE;

GRANT SELECT ON ALL TABLES IN SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE BONDI_MANAGER_ROLE;
GRANT SELECT ON ALL TABLES IN SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE SURRY_HILLS_MANAGER_ROLE;
GRANT SELECT ON ALL DYNAMIC TABLES IN SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE BONDI_MANAGER_ROLE;
GRANT SELECT ON ALL DYNAMIC TABLES IN SCHEMA SYD_FITCLUB_DB.MARTS TO ROLE SURRY_HILLS_MANAGER_ROLE;

-- 2. Create Row-Access Policy (HQ sees all suburbs; Managers see only their studio)
USE ROLE FITCLUB_DE_ROLE;
USE WAREHOUSE FITCLUB_WH;
USE DATABASE SYD_FITCLUB_DB;
USE SCHEMA MARTS;

CREATE OR REPLACE ROW ACCESS POLICY SUBURB_ACCESS_POLICY
AS (studio_suburb VARCHAR) RETURNS BOOLEAN ->
    CASE
        WHEN CURRENT_ROLE() IN ('FITCLUB_DE_ROLE', 'ACCOUNTADMIN', 'SYSADMIN') THEN TRUE
        WHEN CURRENT_ROLE() = 'BONDI_MANAGER_ROLE' AND studio_suburb = 'Bondi' THEN TRUE
        WHEN CURRENT_ROLE() = 'SURRY_HILLS_MANAGER_ROLE' AND studio_suburb = 'Surry Hills' THEN TRUE
        ELSE FALSE
    END;

-- 3. Attach Row-Access Policy to FACT_ATTENDANCE
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.FACT_ATTENDANCE
    ADD ROW ACCESS POLICY SUBURB_ACCESS_POLICY ON (studio_suburb);

-- 4. Test Row-Level Security across roles!
-- Test A: HQ (FITCLUB_DE_ROLE) sees all 5 suburbs (34 bookings)
SELECT studio_suburb, COUNT(*) AS bookings, SUM(amount_paid_aud) AS revenue_aud
FROM FACT_ATTENDANCE
GROUP BY studio_suburb
ORDER BY revenue_aud DESC;

-- Test B: Bondi Manager sees ONLY Bondi rows!
USE ROLE BONDI_MANAGER_ROLE;
USE WAREHOUSE FITCLUB_WH;
SELECT studio_suburb, COUNT(*) AS bookings, SUM(amount_paid_aud) AS revenue_aud
FROM FACT_ATTENDANCE
GROUP BY studio_suburb;

-- Test C: Surry Hills Manager sees ONLY Surry Hills rows!
USE ROLE SURRY_HILLS_MANAGER_ROLE;
USE WAREHOUSE FITCLUB_WH;
SELECT studio_suburb, COUNT(*) AS bookings, SUM(amount_paid_aud) AS revenue_aud
FROM FACT_ATTENDANCE
GROUP BY studio_suburb;

-- Switch back to HQ role
USE ROLE FITCLUB_DE_ROLE;

-- -----------------------------------------------------------------------------
-- PART 2: SERVERLESS DATA QUALITY AUDIT TASK (No Warehouse Needed!)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE TABLE DQ_AUDIT_LOG (
    audit_ts        TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    check_name      VARCHAR,
    failed_records  INT,
    status          VARCHAR
);

-- Create a Serverless Task (Snowflake manages compute automatically)
CREATE OR REPLACE TASK FITCLUB_SERVERLESS_DQ_TASK
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
    SCHEDULE = 'USING CRON 0 7 * * * Australia/Sydney'
AS
INSERT INTO SYD_FITCLUB_DB.MARTS.DQ_AUDIT_LOG (check_name, failed_records, status)
SELECT 'Duplicate Booking IDs in CLEAN_BOOKINGS',
       COUNT(*) - COUNT(DISTINCT booking_id),
       IFF(COUNT(*) - COUNT(DISTINCT booking_id) = 0, 'PASS', 'FAIL')
FROM SYD_FITCLUB_DB.CLEAN.CLEAN_BOOKINGS
UNION ALL
SELECT 'Orphaned Member IDs in FACT_ATTENDANCE',
       COUNT(*),
       IFF(COUNT(*) = 0, 'PASS', 'FAIL')
FROM SYD_FITCLUB_DB.MARTS.FACT_ATTENDANCE f
LEFT JOIN SYD_FITCLUB_DB.MARTS.DIM_MEMBER m ON f.member_id = m.member_id
WHERE m.member_id IS NULL
UNION ALL
SELECT 'Multiple Current Rows per Member (SCD2)',
       COUNT(*),
       IFF(COUNT(*) = 0, 'PASS', 'FAIL')
FROM (
    SELECT member_id FROM SYD_FITCLUB_DB.MARTS.DIM_MEMBER
    WHERE is_current = TRUE GROUP BY member_id HAVING COUNT(*) > 1
);

-- Resume, trigger once immediately to test serverless compute, then suspend!
ALTER TASK FITCLUB_SERVERLESS_DQ_TASK RESUME;
EXECUTE TASK FITCLUB_SERVERLESS_DQ_TASK;

-- Wait ~15 seconds and check the DQ audit log (all 3 checks should show PASS)
SELECT * FROM DQ_AUDIT_LOG ORDER BY audit_ts DESC;

-- Suspend the scheduled task right after testing to protect trial credits
ALTER TASK FITCLUB_SERVERLESS_DQ_TASK SUSPEND;
