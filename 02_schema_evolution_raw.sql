-- =============================================================================
-- 02_SCHEMA_EVOLUTION_RAW.SQL — EXTERNAL STAGE & AUTO-SCHEMA INGESTION
-- =============================================================================
USE ROLE FITCLUB_DE_ROLE;
USE WAREHOUSE FITCLUB_WH;

-- 1. Create Database & Medallion Schemas
CREATE DATABASE IF NOT EXISTS SYD_FITCLUB_DB;
USE DATABASE SYD_FITCLUB_DB;

CREATE SCHEMA IF NOT EXISTS RAW;    -- Bronze
CREATE SCHEMA IF NOT EXISTS CLEAN;  -- Silver
CREATE SCHEMA IF NOT EXISTS MARTS;  -- Gold

USE SCHEMA RAW;

-- 2. Create File Formats (PARSE_HEADER = TRUE lets INFER_SCHEMA read column names)
CREATE OR REPLACE FILE FORMAT FITCLUB_CSV_HEADER_FORMAT
    TYPE = 'CSV'
    FIELD_DELIMITER = ','
    PARSE_HEADER = TRUE
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF = ('NULL', 'null', '');

CREATE OR REPLACE FILE FORMAT FITCLUB_JSON_FORMAT
    TYPE = 'JSON';

-- 3. Create External Stage pointing to your Google Cloud Storage bucket
CREATE OR REPLACE STAGE GCS_FITCLUB_STAGE
    URL = 'gcs://sydney-fitclub-landing-olivia/'
    STORAGE_INTEGRATION = GCS_FITCLUB_INT;

-- 4. Verify Snowflake can see all 4 files inside your GCS bucket!
LIST @GCS_FITCLUB_STAGE;

-- =============================================================================
-- 5. AUTO-CREATE RAW TABLES USING INFER_SCHEMA (Zero manual column typing!)
-- =============================================================================

-- Auto-detect schema from members CSV header
CREATE OR REPLACE TABLE RAW_MEMBERS
    USING TEMPLATE (
        SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
        FROM TABLE(
            INFER_SCHEMA(
                LOCATION => '@GCS_FITCLUB_STAGE/members/',
                FILE_FORMAT => 'FITCLUB_CSV_HEADER_FORMAT'
            )
        )
    );

-- Auto-detect schema from classes CSV header
CREATE OR REPLACE TABLE RAW_CLASSES
    USING TEMPLATE (
        SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
        FROM TABLE(
            INFER_SCHEMA(
                LOCATION => '@GCS_FITCLUB_STAGE/classes/',
                FILE_FORMAT => 'FITCLUB_CSV_HEADER_FORMAT'
            )
        )
    );

-- Auto-detect schema from bookings CSV header
CREATE OR REPLACE TABLE RAW_BOOKINGS
    USING TEMPLATE (
        SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
        FROM TABLE(
            INFER_SCHEMA(
                LOCATION => '@GCS_FITCLUB_STAGE/bookings/',
                FILE_FORMAT => 'FITCLUB_CSV_HEADER_FORMAT'
            )
        )
    );

-- Create Raw Checkins Table (VARIANT for nested wearable JSON)
CREATE OR REPLACE TABLE RAW_CHECKINS (
    raw_data VARIANT,
    loaded_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- =============================================================================
-- 6. LOAD DAY 1 DATA FROM GCS USING MATCH_BY_COLUMN_NAME
-- =============================================================================

COPY INTO RAW_MEMBERS
FROM @GCS_FITCLUB_STAGE/members/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_CSV_HEADER_FORMAT')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

COPY INTO RAW_CLASSES
FROM @GCS_FITCLUB_STAGE/classes/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_CSV_HEADER_FORMAT')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

-- ON_ERROR = 'CONTINUE' skips the intentional 'two' & '25:61:00' dirty rows
COPY INTO RAW_BOOKINGS
FROM @GCS_FITCLUB_STAGE/bookings/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_CSV_HEADER_FORMAT')
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
ON_ERROR = 'CONTINUE';

COPY INTO RAW_CHECKINS (raw_data)
FROM @GCS_FITCLUB_STAGE/checkins/
FILE_FORMAT = (FORMAT_NAME = 'FITCLUB_JSON_FORMAT');

-- 7. Verify row counts across all 4 Bronze tables
SELECT 'RAW_MEMBERS'  AS table_name, COUNT(*) AS row_count FROM RAW_MEMBERS  UNION ALL
SELECT 'RAW_CLASSES'  AS table_name, COUNT(*) AS row_count FROM RAW_CLASSES  UNION ALL
SELECT 'RAW_BOOKINGS' AS table_name, COUNT(*) AS row_count FROM RAW_BOOKINGS UNION ALL
SELECT 'RAW_CHECKINS' AS table_name, COUNT(*) AS row_count FROM RAW_CHECKINS;
