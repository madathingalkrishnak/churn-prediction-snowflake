-- ============================================================
-- Section 1: Snowflake Setup & Infrastructure
-- Database, schemas, warehouses, file formats, and stages
-- ============================================================

USE ROLE ACCOUNTADMIN;

-- Create the project database
CREATE DATABASE IF NOT EXISTS CHURN_ANALYTICS;
USE DATABASE CHURN_ANALYTICS;

-- Create schemas (medallion architecture)
CREATE SCHEMA IF NOT EXISTS RAW;         -- Landing zone for raw data
CREATE SCHEMA IF NOT EXISTS STAGING;     -- Cleaned and conformed data
CREATE SCHEMA IF NOT EXISTS ANALYTICS;   -- Star schema for analysis
CREATE SCHEMA IF NOT EXISTS ML;          -- ML models, UDFs, scoring
CREATE SCHEMA IF NOT EXISTS MONITORING;  -- Alerting and health checks

-- ============================================================
-- Virtual warehouses (separated by workload)
-- ============================================================

CREATE WAREHOUSE IF NOT EXISTS LOAD_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

CREATE WAREHOUSE IF NOT EXISTS ANALYTICS_WH
  WAREHOUSE_SIZE = 'SMALL'
  AUTO_SUSPEND = 300
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

CREATE WAREHOUSE IF NOT EXISTS ML_WH
  WAREHOUSE_SIZE = 'MEDIUM'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

-- ============================================================
-- File format and internal stage for CSV loading
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.RAW;
USE WAREHOUSE LOAD_WH;

CREATE OR REPLACE FILE FORMAT csv_format
  TYPE = 'CSV'
  FIELD_DELIMITER = ','
  SKIP_HEADER = 1
  NULL_IF = ('NULL', 'null', '')
  EMPTY_FIELD_AS_NULL = TRUE
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE
  DATE_FORMAT = 'YYYY-MM-DD'
  TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS';

CREATE OR REPLACE STAGE churn_data_stage
  FILE_FORMAT = csv_format;

-- ============================================================
-- Raw landing tables
-- ============================================================

CREATE OR REPLACE TABLE RAW.raw_customers (
    customer_id         VARCHAR(50),
    signup_date         DATE,
    customer_name       VARCHAR(200),
    email               VARCHAR(200),
    phone               VARCHAR(50),
    city                VARCHAR(100),
    state               VARCHAR(100),
    country             VARCHAR(100),
    age                 INTEGER,
    gender              VARCHAR(20),
    income_bracket      VARCHAR(50),
    acquisition_channel VARCHAR(100),
    plan_type           VARCHAR(50),
    monthly_charge      DECIMAL(10,2),
    contract_length     INTEGER,
    payment_method      VARCHAR(50),
    is_churned          BOOLEAN,
    churn_date          DATE,
    churn_reason        VARCHAR(500),
    loaded_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE RAW.raw_transactions (
    transaction_id      VARCHAR(50),
    customer_id         VARCHAR(50),
    transaction_date    TIMESTAMP_NTZ,
    transaction_type    VARCHAR(50),
    product_id          VARCHAR(50),
    product_category    VARCHAR(100),
    amount              DECIMAL(12,2),
    quantity            INTEGER,
    discount_applied    DECIMAL(5,2),
    payment_method      VARCHAR(50),
    status              VARCHAR(30),
    loaded_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE RAW.raw_customer_events (
    event_id            VARCHAR(50),
    customer_id         VARCHAR(50),
    event_timestamp     TIMESTAMP_NTZ,
    event_type          VARCHAR(100),
    event_category      VARCHAR(100),
    event_detail        VARCHAR(500),
    device_type         VARCHAR(50),
    session_id          VARCHAR(100),
    loaded_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE RAW.raw_support_tickets (
    ticket_id           VARCHAR(50),
    customer_id         VARCHAR(50),
    created_date        TIMESTAMP_NTZ,
    resolved_date       TIMESTAMP_NTZ,
    category            VARCHAR(100),
    priority            VARCHAR(20),
    satisfaction_score  INTEGER,
    resolution_time_hrs DECIMAL(10,2),
    agent_id            VARCHAR(50),
    loaded_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE RAW.raw_products (
    product_id          VARCHAR(50),
    product_name        VARCHAR(200),
    product_category    VARCHAR(100),
    product_type        VARCHAR(50),
    base_price          DECIMAL(10,2),
    launch_date         DATE,
    is_active           BOOLEAN,
    loaded_at           TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);
