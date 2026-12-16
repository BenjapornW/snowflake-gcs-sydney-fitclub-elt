-- =============================================================================
-- 04_MARTS_SCD2.SQL — GOLD STAR SCHEMA & DECLARATIVE SCD TYPE 2 (SYDNEY FITCLUB)
-- =============================================================================
USE ROLE FITCLUB_DE_ROLE;
USE WAREHOUSE FITCLUB_WH;
USE DATABASE SYD_FITCLUB_DB;
USE SCHEMA MARTS;

-- 1. Calendar Dimension (DIM_DATE)
CREATE OR REPLACE TABLE DIM_DATE AS
WITH date_spine AS (
    SELECT DATEADD(DAY, ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1, '2026-11-01'::DATE) AS full_date
    FROM TABLE(GENERATOR(ROWCOUNT => 90))
)
SELECT 
    TO_NUMBER(TO_CHAR(full_date, 'YYYYMMDD')) AS date_key,
    full_date,
    DAYNAME(full_date) AS day_name,
    CASE WHEN DAYOFWEEK(full_date) IN (0, 6) THEN TRUE ELSE FALSE END AS is_weekend
FROM date_spine;

-- 2. Class Dimension (DIM_CLASS — SCD Type 1 Dynamic Table)
CREATE OR REPLACE DYNAMIC TABLE DIM_CLASS
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY class_id) AS class_key,
    class_id,
    class_name,
    category,
    studio_suburb,
    instructor,
    class_time,
    price_aud,
    updated_at
FROM SYD_FITCLUB_DB.CLEAN.CLEAN_CLASSES;

-- 3. Member Dimension (DIM_MEMBER — Declarative SCD Type 2 via LEAD()!)
-- Zero MERGE boilerplate: LEAD(updated_at) automatically closes expired tiers when Day 2 arrives
CREATE OR REPLACE DYNAMIC TABLE DIM_MEMBER
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY member_id, updated_at) AS member_key,
    member_id,
    full_name,
    email,
    email_domain,
    phone,
    suburb,
    membership_tier,
    join_date,
    updated_at AS valid_from,
    COALESCE(
        LEAD(updated_at) OVER (PARTITION BY member_id ORDER BY updated_at),
        '9999-12-31 23:59:59'::TIMESTAMP_NTZ
    ) AS valid_to,
    CASE 
        WHEN LEAD(updated_at) OVER (PARTITION BY member_id ORDER BY updated_at) IS NULL THEN TRUE 
        ELSE FALSE 
    END AS is_current
FROM SYD_FITCLUB_DB.CLEAN.CLEAN_MEMBERS;

-- 4. Attendance & Revenue Fact Table (FACT_ATTENDANCE — Chained Dynamic Table)
CREATE OR REPLACE DYNAMIC TABLE FACT_ATTENDANCE
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    b.booking_id,
    TO_NUMBER(TO_CHAR(b.booking_date, 'YYYYMMDD')) AS date_key,
    b.booking_date,
    b.booking_ts,
    b.member_id,
    c.class_key,
    b.class_id,
    c.studio_suburb,
    c.category AS class_category,
    c.instructor,
    b.status AS attendance_status,
    b.payment_method,
    b.credits_used,
    b.amount_paid_aud
FROM SYD_FITCLUB_DB.CLEAN.CLEAN_BOOKINGS b
LEFT JOIN SYD_FITCLUB_DB.MARTS.DIM_CLASS c
    ON b.class_id = c.class_id;

-- 5. Verify Gold Star Schema counts
SELECT 'DIM_DATE'        AS table_name, COUNT(*) AS row_count FROM DIM_DATE        UNION ALL
SELECT 'DIM_CLASS'       AS table_name, COUNT(*) AS row_count FROM DIM_CLASS       UNION ALL
SELECT 'DIM_MEMBER'      AS table_name, COUNT(*) AS row_count FROM DIM_MEMBER      UNION ALL
SELECT 'FACT_ATTENDANCE' AS table_name, COUNT(*) AS row_count FROM FACT_ATTENDANCE;
