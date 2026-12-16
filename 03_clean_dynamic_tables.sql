-- =============================================================================
-- 03_CLEAN_DYNAMIC_TABLES.SQL — DECLARATIVE SILVER LAYER (SYDNEY FITCLUB)
-- =============================================================================
USE ROLE FITCLUB_DE_ROLE;
USE WAREHOUSE FITCLUB_WH;
USE DATABASE SYD_FITCLUB_DB;
USE SCHEMA CLEAN;

-- 1. Clean Members Dynamic Table (Deduplicated + Standardized Emails)
CREATE OR REPLACE DYNAMIC TABLE CLEAN_MEMBERS
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    "member_id"::INT                                    AS member_id,
    TRIM("full_name")::VARCHAR                          AS full_name,
    LOWER(TRIM("email"))::VARCHAR                       AS email,
    SPLIT_PART(LOWER(TRIM("email")), '@', 2)::VARCHAR   AS email_domain,
    TRIM("phone")::VARCHAR                              AS phone,
    TRIM("suburb")::VARCHAR                             AS suburb,
    TRIM("membership_tier")::VARCHAR                    AS membership_tier,
    TRY_TO_DATE("join_date"::VARCHAR)                   AS join_date,
    TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR)         AS updated_at
FROM SYD_FITCLUB_DB.RAW.RAW_MEMBERS
WHERE "member_id" IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY "member_id", "updated_at" 
    ORDER BY TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR) DESC
) = 1;

-- 2. Clean Classes Dynamic Table
CREATE OR REPLACE DYNAMIC TABLE CLEAN_CLASSES
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    "class_id"::INT                                     AS class_id,
    TRIM("class_name")::VARCHAR                         AS class_name,
    TRIM("category")::VARCHAR                           AS category,
    TRIM("studio_suburb")::VARCHAR                      AS studio_suburb,
    TRIM("instructor")::VARCHAR                         AS instructor,
    TRIM("class_time")::VARCHAR                         AS class_time,
    "price_aud"::NUMBER(8, 2)                           AS price_aud,
    TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR)         AS updated_at
FROM SYD_FITCLUB_DB.RAW.RAW_CLASSES
WHERE "class_id" IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY "class_id" 
    ORDER BY TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR) DESC
) = 1;

-- 3. Clean Bookings Dynamic Table (Filters out '25:61:00', casts 'two', deduplicates 9001)
CREATE OR REPLACE DYNAMIC TABLE CLEAN_BOOKINGS
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    "booking_id"::INT                                           AS booking_id,
    "member_id"::INT                                            AS member_id,
    "class_id"::INT                                             AS class_id,
    TRY_TO_TIMESTAMP_NTZ("booking_ts"::VARCHAR)                 AS booking_ts,
    CAST(TRY_TO_TIMESTAMP_NTZ("booking_ts"::VARCHAR) AS DATE)   AS booking_date,
    UPPER(TRIM("status"))::VARCHAR                              AS status,
    UPPER(TRIM("payment_method"))::VARCHAR                      AS payment_method,
    COALESCE(TRY_TO_NUMBER("credits_used"::VARCHAR), 1)         AS credits_used,
    "amount_paid_aud"::NUMBER(8, 2)                             AS amount_paid_aud,
    TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR)                 AS updated_at
FROM SYD_FITCLUB_DB.RAW.RAW_BOOKINGS
WHERE TRY_TO_TIMESTAMP_NTZ("booking_ts"::VARCHAR) IS NOT NULL   -- Drops corrupt '25:61:00' row (9035)
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY "booking_id" 
    ORDER BY TRY_TO_TIMESTAMP_NTZ("updated_at"::VARCHAR) DESC
) = 1;

-- 4. Clean Wearable Heart-Rate Zones Dynamic Table (LATERAL FLATTEN + TRY_TO_NUMBER)
CREATE OR REPLACE DYNAMIC TABLE CLEAN_CHECKIN_ZONES
    TARGET_LAG = '24 hours'
    WAREHOUSE = FITCLUB_WH
AS
SELECT 
    c.raw_data:checkin_id::VARCHAR                                  AS checkin_id,
    c.raw_data:member_id::INT                                       AS member_id,
    c.raw_data:booking_id::INT                                      AS booking_id,
    TRY_TO_TIMESTAMP_NTZ(c.raw_data:checkin_ts::VARCHAR)            AS checkin_ts,
    c.raw_data:wearable.brand::VARCHAR                              AS wearable_brand,
    c.raw_data:wearable.metrics.avg_hr::INT                         AS avg_hr,
    TRY_TO_NUMBER(c.raw_data:wearable.metrics.calories::VARCHAR)    AS clean_calories,
    z.value:zone::VARCHAR                                           AS hr_zone,
    z.value:mins::INT                                               AS zone_mins
FROM SYD_FITCLUB_DB.RAW.RAW_CHECKINS c,
LATERAL FLATTEN(input => c.raw_data:wearable.metrics.zones) z
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY c.raw_data:checkin_id::VARCHAR, z.index 
    ORDER BY c.loaded_at DESC
) = 1;

-- 5. Verify Silver Dynamic Table row counts
-- (CLEAN_BOOKINGS drops from 36 -> 34 after removing duplicate 9001 & corrupt 9035)
SELECT 'CLEAN_MEMBERS'       AS table_name, COUNT(*) AS row_count FROM CLEAN_MEMBERS       UNION ALL
SELECT 'CLEAN_CLASSES'       AS table_name, COUNT(*) AS row_count FROM CLEAN_CLASSES       UNION ALL
SELECT 'CLEAN_BOOKINGS'      AS table_name, COUNT(*) AS row_count FROM CLEAN_BOOKINGS      UNION ALL
SELECT 'CLEAN_CHECKIN_ZONES' AS table_name, COUNT(*) AS row_count FROM CLEAN_CHECKIN_ZONES;
