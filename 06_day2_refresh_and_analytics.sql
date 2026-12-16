-- =============================================================================
-- 06_DAY2_REFRESH_AND_ANALYTICS.SQL — INCREMENTAL GCS LOAD, KPIs & CLEANUP
-- =============================================================================
USE ROLE FITCLUB_DE_ROLE;
USE WAREHOUSE FITCLUB_WH;
USE DATABASE SYD_FITCLUB_DB;
USE SCHEMA RAW;

-- 1. Load Day 2 Delta Files from Google Cloud Storage
COPY INTO RAW_MEMBERS
FROM @GCS_FITCLUB_STAGE/members/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_CSV_HEADER_FORMAT')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

COPY INTO RAW_BOOKINGS
FROM @GCS_FITCLUB_STAGE/bookings/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_CSV_HEADER_FORMAT')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
ON_ERROR = 'CONTINUE';

COPY INTO RAW_CHECKINS (raw_data)
FROM @GCS_FITCLUB_STAGE/checkins/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_JSON_FORMAT');

-- 2. Trigger Immediate Refresh of Silver & Gold Dynamic Tables
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_MEMBERS REFRESH;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_BOOKINGS REFRESH;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_CHECKIN_ZONES REFRESH;

ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.DIM_MEMBER REFRESH;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.FACT_ATTENDANCE REFRESH;

-- 3. Verify Declarative LEAD() SCD Type 2 History for Chloe Nguyen (102) & Jack Thompson (103)!
USE SCHEMA MARTS;

SELECT member_key, member_id, full_name, suburb, membership_tier, valid_from, valid_to, is_current
FROM DIM_MEMBER
WHERE member_id IN (102, 103)
ORDER BY member_id, member_key;

-- -----------------------------------------------------------------------------
-- 4. EXECUTIVE BUSINESS ANALYTICS (AUD)
-- -----------------------------------------------------------------------------

-- KPI 1: Revenue & Attendance by Sydney Studio Suburb
SELECT 
    studio_suburb,
    COUNT(*) AS total_bookings,
    COUNT_IF(attendance_status = 'ATTENDED') AS attended_classes,
    ROUND(COUNT_IF(attendance_status = 'NO_SHOW') / NULLIF(COUNT(*), 0) * 100, 1) AS no_show_rate_pct,
    SUM(CASE WHEN attendance_status <> 'CANCELLED' THEN amount_paid_aud ELSE 0 END) AS net_revenue_aud
FROM FACT_ATTENDANCE
GROUP BY studio_suburb
ORDER BY net_revenue_aud DESC;

-- KPI 2: Class Category Popularity & Average Wearable Calories Burned
SELECT 
    f.class_category,
    COUNT(DISTINCT f.booking_id) AS total_bookings,
    SUM(CASE WHEN f.attendance_status <> 'CANCELLED' THEN f.amount_paid_aud ELSE 0 END) AS revenue_aud,
    ROUND(AVG(z.avg_hr), 0) AS avg_heart_rate_bpm,
    ROUND(AVG(z.clean_calories), 0) AS avg_calories_burned
FROM FACT_ATTENDANCE f
LEFT JOIN SYD_FITCLUB_DB.CLEAN.CLEAN_CHECKIN_ZONES z
    ON f.booking_id = z.booking_id
WHERE f.attendance_status = 'ATTENDED'
GROUP BY f.class_category
ORDER BY revenue_aud DESC;

-- KPI 3: Payment Method Breakdown (Apple Pay, Direct Debit, Card, Afterpay)
SELECT 
    payment_method,
    COUNT(*) AS bookings,
    SUM(amount_paid_aud) AS net_revenue_aud
FROM FACT_ATTENDANCE
WHERE attendance_status <> 'CANCELLED'
GROUP BY payment_method
ORDER BY net_revenue_aud DESC;

-- -----------------------------------------------------------------------------
-- 5. SAFE COST PAUSE (Run after taking dashboard screenshots!)
-- -----------------------------------------------------------------------------
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_MEMBERS SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_CLASSES SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_BOOKINGS SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.CLEAN.CLEAN_CHECKIN_ZONES SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.DIM_CLASS SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.DIM_MEMBER SUSPEND;
ALTER DYNAMIC TABLE SYD_FITCLUB_DB.MARTS.FACT_ATTENDANCE SUSPEND;
ALTER TASK IF EXISTS SYD_FITCLUB_DB.MARTS.FITCLUB_SERVERLESS_DQ_TASK SUSPEND;
ALTER WAREHOUSE FITCLUB_WH SUSPEND;
