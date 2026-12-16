# Sydney FitClub: Cloud-Native ELT Pipeline (GCS + Snowflake)

![Project Cover](img/fitclub-slide-1-cover.gif)

An end-to-end cloud data engineering and analytics pipeline built with **Google Cloud Storage (GCS)** and **Snowflake**. This project ingests daily class bookings, member signups, and nested wearable heart-rate logs for **Sydney FitClub**—a boutique fitness and Muay Thai studio across Sydney (`Surry Hills`, `Bondi`, `Newtown`, `Barangaroo`, and `Chatswood`)—and transforms them into a governed **Star Schema** powering an executive dashboard.

---

## Architecture Overview

![Project Diagram](img/fitclub-slide-2-diagram.gif)

```text
[ Google Cloud Storage (gs://sydney-fitclub-landing-olivia/) ]
           │
           ├──► Keyless Storage Integration & External Stage
           │
           ▼  (INFER_SCHEMA + MATCH_BY_COLUMN_NAME)
┌───────────────────────────┐
│      1. RAW (Bronze)      │  Auto-detected CSV tables + raw JSON VARIANT
└───────────────────────────┘
           │
           ▼  (Declarative Dynamic Tables + LATERAL FLATTEN)
┌───────────────────────────┐
│     2. CLEAN (Silver)     │  Deduplicated bookings & flattened wearable HR zones
└───────────────────────────┘
           │
           ▼  (Declarative LEAD() SCD Type 2 + Star Schema)
┌───────────────────────────┐
│      3. MARTS (Gold)      │  DIM_MEMBER (SCD2), DIM_CLASS, DIM_DATE, FACT_ATTENDANCE
└───────────────────────────┘
           │
           ▼  (Row-Access Policy by Suburb + Serverless DQ Audit Task)
[ Snowsight Studio Dashboard (HQ vs. Suburb Managers) ]
```

---

## Live Row-Level Security (`ROW ACCESS POLICY`) Showcase

Attached to `FACT_ATTENDANCE`, `SUBURB_ACCESS_POLICY` dynamically filters dashboard metrics at query time based on the active Snowflake role—without duplicating tables or views:

### 1. HQ / Admin View (`ACCOUNTADMIN` / `FITCLUB_DE_ROLE`) — Full Access Across All 5 Sydney Suburbs
![HQ Dashboard View](img/dashboard_rls_accountadmin.png)

### 2. Bondi Studio Manager View (`BONDI_MANAGER_ROLE`) — Filtered Automatically to Bondi Only
![Bondi Manager Dashboard View](img/dashboard_rls_bondi_manager.png)

### 3. Surry Hills Studio Manager View (`SURRY_HILLS_MANAGER_ROLE`) — Filtered Automatically to Surry Hills Only
![Surry Hills Manager Dashboard View](img/dashboard_rls_surreyhill_manager.png)

---

## Key Engineering Highlights

* **Keyless Cross-Cloud Ingestion (GCS + Snowflake):** Connects Snowflake directly to a Google Cloud Storage bucket (`australia-southeast1`) via a `STORAGE INTEGRATION` and IAM service account—zero static JSON keys or credentials stored in code.
* **Zero-Boilerplate Schema Evolution:** Uses `INFER_SCHEMA` (`PARSE_HEADER = TRUE`) and `MATCH_BY_COLUMN_NAME` to automatically generate table schemas from incoming CSV headers.
* **Declarative Pipeline & `LEAD()` SCD Type 2:** Replaces manual `MERGE` statements with chained **Dynamic Tables** (`TARGET_LAG = '24 hours'`), using the `LEAD(updated_at)` window function to automatically expire old membership tiers (`Drop-In` → `Unlimited Monthly`) and track studio relocations.
* **Semi-Structured Wearable Analytics:** Unpacks nested Apple Watch, Garmin, and Whoop heart-rate zones (`Cardio`, `Peak`, `Fat Burn`) using `LATERAL FLATTEN()` and safely casts messy string numbers (`"five_hundred"`) via `TRY_TO_NUMBER()`.
* **Row-Level Security (`ROW ACCESS POLICY`):** Enforces suburb-level data governance so `BONDI_MANAGER_ROLE` and `SURRY_HILLS_MANAGER_ROLE` only see attendance and AUD revenue for their assigned studio, while HQ sees all Sydney locations.
* **Serverless Data Quality & FinOps:** Runs scheduled data quality checks (`DQ_AUDIT_LOG`) on **Serverless Tasks** (per-second billing without waking a dedicated warehouse) and enforces a 5-credit monthly Resource Monitor.

---

## Repository Structure

| File | Step | Description |
| :--- | :--- | :--- |
| `01_gcs_integration.sql` | **Cloud & Role Setup** | Creates `FITCLUB_DE_ROLE`, an `X-Small` auto-suspending warehouse, a 5-credit Resource Monitor, and the `GCS_FITCLUB_INT` storage integration. |
| `02_schema_evolution_raw.sql` | **Bronze Ingestion** | Connects `@GCS_FITCLUB_STAGE`, auto-creates `RAW` tables via `INFER_SCHEMA`, and loads Day 1 CSV/JSON files from Google Cloud Storage. |
| `03_clean_dynamic_tables.sql` | **Silver Layer** | Builds declarative Dynamic Tables that remove duplicate bookings, filter invalid timestamps (`25:61:00`), standardize emails, and flatten wearable HR zones. |
| `04_marts_scd2.sql` | **Gold Star Schema** | Builds `DIM_DATE`, `DIM_CLASS`, `DIM_MEMBER` (declarative SCD Type 2 using `LEAD()`), and `FACT_ATTENDANCE`. |
| `05_rls_and_serverless_dq.sql` | **Governance & DQ** | Applies `SUBURB_ACCESS_POLICY` row-level security for studio managers and creates a scheduled **Serverless Task** to audit data quality. |
| `06_day2_refresh_and_analytics.sql` | **Incremental Refresh & KPIs** | Loads Day 2 GCS delta files, refreshes Dynamic Tables, verifies SCD Type 2 history, runs AUD executive KPIs, and suspends compute. |
| `sydney_fitclub_dashboard.dash` | **Snowsight Dashboard** | Interactive Snowsight dashboard tracking AUD revenue, studio suburb performance, wearable calories/BPM, and payment method mix. |

---

## Business Insights (Sydney FitClub)

* **Studio Performance:** Tracks attendance rates, no-show percentages, and net AUD revenue across `Surry Hills`, `Bondi`, `Newtown`, `Barangaroo`, and `Chatswood`.
* **Wearable Intensity:** Links booking attendance with wearable telemetry (`Muay Thai` and `HIIT` classes average `155–169 BPM` and `500–630 kcal` burned per session).
* **Member Lifecycle:** Preserves point-in-time membership tier upgrades (`10-Class Pack` / `Drop-In` → `Unlimited Monthly`) without losing historical booking context.

