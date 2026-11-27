-- ============================================================
-- Section 3: Dimensional Model (Star Schema)
-- Dimension tables, fact tables, and ETL transformations
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.ANALYTICS;

-- ============================================================
-- 3.1 Dimension Tables
-- ============================================================

-- DIM_CUSTOMER (SCD Type 1)
CREATE OR REPLACE TABLE ANALYTICS.dim_customer (
    customer_key        INTEGER AUTOINCREMENT,
    customer_id         VARCHAR(50) NOT NULL,
    customer_name       VARCHAR(200),
    email               VARCHAR(200),
    city                VARCHAR(100),
    state               VARCHAR(100),
    country             VARCHAR(100),
    age                 INTEGER,
    age_group           VARCHAR(30),
    gender              VARCHAR(20),
    income_bracket      VARCHAR(50),
    acquisition_channel VARCHAR(100),
    plan_type           VARCHAR(50),
    monthly_charge      DECIMAL(10,2),
    contract_length     INTEGER,
    contract_type       VARCHAR(30),
    payment_method      VARCHAR(50),
    signup_date         DATE,
    tenure_days         INTEGER,
    tenure_bucket       VARCHAR(30),
    is_churned          BOOLEAN,
    churn_date          DATE,
    churn_reason        VARCHAR(500),
    customer_segment    VARCHAR(50),
    effective_date      DATE DEFAULT CURRENT_DATE(),
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_dim_customer PRIMARY KEY (customer_key)
);

-- DIM_DATE (pre-populated with 7 years)
CREATE OR REPLACE TABLE ANALYTICS.dim_date (
    date_key            INTEGER NOT NULL,
    full_date           DATE NOT NULL,
    day_of_week         INTEGER,
    day_name            VARCHAR(10),
    day_of_month        INTEGER,
    day_of_year         INTEGER,
    week_of_year        INTEGER,
    month_number        INTEGER,
    month_name          VARCHAR(10),
    month_short         VARCHAR(3),
    quarter             INTEGER,
    quarter_name        VARCHAR(5),
    year                INTEGER,
    year_month          VARCHAR(7),
    year_quarter        VARCHAR(7),
    is_weekend          BOOLEAN,
    is_month_end        BOOLEAN,
    is_quarter_end      BOOLEAN,
    fiscal_year         INTEGER,
    fiscal_quarter      INTEGER,
    CONSTRAINT pk_dim_date PRIMARY KEY (date_key)
);

-- Populate dim_date
INSERT INTO ANALYTICS.dim_date
WITH date_spine AS (
    SELECT DATEADD(day, SEQ4(), '2020-01-01'::DATE) AS full_date
    FROM TABLE(GENERATOR(ROWCOUNT => 2557))
    WHERE full_date <= '2026-12-31'
)
SELECT
    TO_NUMBER(TO_CHAR(full_date, 'YYYYMMDD'))                AS date_key,
    full_date,
    DAYOFWEEKISO(full_date)                                   AS day_of_week,
    DAYNAME(full_date)                                        AS day_name,
    DAY(full_date)                                            AS day_of_month,
    DAYOFYEAR(full_date)                                      AS day_of_year,
    WEEKOFYEAR(full_date)                                     AS week_of_year,
    MONTH(full_date)                                          AS month_number,
    MONTHNAME(full_date)                                      AS month_name,
    LEFT(MONTHNAME(full_date), 3)                             AS month_short,
    QUARTER(full_date)                                        AS quarter,
    'Q' || QUARTER(full_date)                                 AS quarter_name,
    YEAR(full_date)                                           AS year,
    TO_CHAR(full_date, 'YYYY-MM')                             AS year_month,
    YEAR(full_date) || '-Q' || QUARTER(full_date)             AS year_quarter,
    DAYOFWEEKISO(full_date) IN (6, 7)                         AS is_weekend,
    full_date = LAST_DAY(full_date)                           AS is_month_end,
    full_date = LAST_DAY(full_date) AND MONTH(full_date) IN (3, 6, 9, 12) AS is_quarter_end,
    YEAR(full_date)                                           AS fiscal_year,
    QUARTER(full_date)                                        AS fiscal_quarter
FROM date_spine;

-- DIM_PRODUCT
CREATE OR REPLACE TABLE ANALYTICS.dim_product (
    product_key         INTEGER AUTOINCREMENT,
    product_id          VARCHAR(50) NOT NULL,
    product_name        VARCHAR(200),
    product_category    VARCHAR(100),
    product_type        VARCHAR(50),
    base_price          DECIMAL(10,2),
    price_tier          VARCHAR(30),
    launch_date         DATE,
    is_active           BOOLEAN,
    effective_date      DATE DEFAULT CURRENT_DATE(),
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_dim_product PRIMARY KEY (product_key)
);

-- DIM_CHANNEL
CREATE OR REPLACE TABLE ANALYTICS.dim_channel (
    channel_key         INTEGER AUTOINCREMENT,
    channel_name        VARCHAR(100),
    channel_category    VARCHAR(50),
    is_paid             BOOLEAN,
    CONSTRAINT pk_dim_channel PRIMARY KEY (channel_key)
);

INSERT INTO ANALYTICS.dim_channel (channel_name, channel_category, is_paid)
VALUES
    ('Organic Search', 'organic', FALSE),
    ('Paid Search', 'paid', TRUE),
    ('Social Media', 'organic', FALSE),
    ('Referral', 'referral', FALSE),
    ('Direct', 'direct', FALSE),
    ('Email Campaign', 'paid', TRUE),
    ('Unknown', 'unknown', FALSE);

-- ============================================================
-- 3.2 Fact Tables
-- ============================================================

CREATE OR REPLACE TABLE ANALYTICS.fact_transaction (
    transaction_key     INTEGER AUTOINCREMENT,
    transaction_id      VARCHAR(50) NOT NULL,
    customer_key        INTEGER NOT NULL,
    product_key         INTEGER NOT NULL,
    date_key            INTEGER NOT NULL,
    amount              DECIMAL(12,2),
    quantity            INTEGER,
    discount_applied    DECIMAL(5,2),
    net_amount          DECIMAL(12,2),
    transaction_type    VARCHAR(50),
    payment_method      VARCHAR(50),
    status              VARCHAR(30),
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_fact_transaction PRIMARY KEY (transaction_key),
    CONSTRAINT fk_ft_customer FOREIGN KEY (customer_key) REFERENCES dim_customer(customer_key),
    CONSTRAINT fk_ft_product FOREIGN KEY (product_key) REFERENCES dim_product(product_key),
    CONSTRAINT fk_ft_date FOREIGN KEY (date_key) REFERENCES dim_date(date_key)
);

CREATE OR REPLACE TABLE ANALYTICS.fact_customer_event (
    event_key           INTEGER AUTOINCREMENT,
    event_id            VARCHAR(50) NOT NULL,
    customer_key        INTEGER NOT NULL,
    date_key            INTEGER NOT NULL,
    event_count         INTEGER DEFAULT 1,
    event_type          VARCHAR(100),
    event_category      VARCHAR(100),
    device_type         VARCHAR(50),
    session_id          VARCHAR(100),
    event_hour          INTEGER,
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_fact_event PRIMARY KEY (event_key),
    CONSTRAINT fk_fe_customer FOREIGN KEY (customer_key) REFERENCES dim_customer(customer_key),
    CONSTRAINT fk_fe_date FOREIGN KEY (date_key) REFERENCES dim_date(date_key)
);

CREATE OR REPLACE TABLE ANALYTICS.fact_support_ticket (
    ticket_key          INTEGER AUTOINCREMENT,
    ticket_id           VARCHAR(50) NOT NULL,
    customer_key        INTEGER NOT NULL,
    created_date_key    INTEGER NOT NULL,
    resolved_date_key   INTEGER,
    resolution_time_hrs DECIMAL(10,2),
    satisfaction_score  INTEGER,
    category            VARCHAR(100),
    priority            VARCHAR(20),
    agent_id            VARCHAR(50),
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_fact_ticket PRIMARY KEY (ticket_key),
    CONSTRAINT fk_fst_customer FOREIGN KEY (customer_key) REFERENCES dim_customer(customer_key),
    CONSTRAINT fk_fst_created FOREIGN KEY (created_date_key) REFERENCES dim_date(date_key)
);

CREATE OR REPLACE TABLE ANALYTICS.fact_churn_score (
    score_key           INTEGER AUTOINCREMENT,
    customer_key        INTEGER NOT NULL,
    score_date_key      INTEGER NOT NULL,
    churn_probability   DECIMAL(5,4),
    churn_risk_tier     VARCHAR(20),
    risk_score          INTEGER,
    model_version       VARCHAR(50),
    scoring_run_id      VARCHAR(100),
    top_factor_1        VARCHAR(100),
    top_factor_1_value  DECIMAL(10,4),
    top_factor_2        VARCHAR(100),
    top_factor_2_value  DECIMAL(10,4),
    top_factor_3        VARCHAR(100),
    top_factor_3_value  DECIMAL(10,4),
    load_timestamp      TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_fact_score PRIMARY KEY (score_key),
    CONSTRAINT fk_fs_customer FOREIGN KEY (customer_key) REFERENCES dim_customer(customer_key),
    CONSTRAINT fk_fs_date FOREIGN KEY (score_date_key) REFERENCES dim_date(date_key)
);

-- ============================================================
-- 3.3 ETL: Raw -> Analytics
-- ============================================================

USE WAREHOUSE LOAD_WH;

-- Load dim_customer
INSERT INTO ANALYTICS.dim_customer (
    customer_id, customer_name, email, city, state, country,
    age, age_group, gender, income_bracket, acquisition_channel,
    plan_type, monthly_charge, contract_length, contract_type,
    payment_method, signup_date, tenure_days, tenure_bucket,
    is_churned, churn_date, churn_reason, customer_segment
)
SELECT
    customer_id, customer_name, email, city, state, country, age,
    CASE
        WHEN age BETWEEN 18 AND 25 THEN '18-25'
        WHEN age BETWEEN 26 AND 35 THEN '26-35'
        WHEN age BETWEEN 36 AND 45 THEN '36-45'
        WHEN age BETWEEN 46 AND 55 THEN '46-55'
        WHEN age BETWEEN 56 AND 65 THEN '56-65'
        ELSE '65+'
    END AS age_group,
    gender, income_bracket, acquisition_channel, plan_type, monthly_charge, contract_length,
    CASE
        WHEN contract_length = 1 THEN 'Month-to-Month'
        WHEN contract_length = 6 THEN '6-Month'
        WHEN contract_length = 12 THEN 'Annual'
        WHEN contract_length = 24 THEN '2-Year'
        ELSE 'Other'
    END AS contract_type,
    payment_method,
    signup_date::DATE,
    DATEDIFF(day, signup_date::DATE, COALESCE(churn_date::DATE, CURRENT_DATE())) AS tenure_days,
    CASE
        WHEN DATEDIFF(day, signup_date::DATE, COALESCE(churn_date::DATE, CURRENT_DATE())) <= 90 THEN '0-90 days'
        WHEN DATEDIFF(day, signup_date::DATE, COALESCE(churn_date::DATE, CURRENT_DATE())) <= 180 THEN '91-180 days'
        WHEN DATEDIFF(day, signup_date::DATE, COALESCE(churn_date::DATE, CURRENT_DATE())) <= 365 THEN '181-365 days'
        ELSE '365+ days'
    END AS tenure_bucket,
    is_churned, churn_date::DATE, churn_reason,
    'Unclassified' AS customer_segment
FROM RAW.raw_customers;

-- Load dim_product
INSERT INTO ANALYTICS.dim_product (
    product_id, product_name, product_category, product_type,
    base_price, price_tier, launch_date, is_active
)
SELECT
    product_id, product_name, product_category, product_type, base_price,
    CASE
        WHEN base_price < 20 THEN 'Budget'
        WHEN base_price < 100 THEN 'Mid-Range'
        ELSE 'Premium'
    END AS price_tier,
    launch_date::DATE, is_active
FROM RAW.raw_products;

-- Load fact_transaction
INSERT INTO ANALYTICS.fact_transaction (
    transaction_id, customer_key, product_key, date_key,
    amount, quantity, discount_applied, net_amount,
    transaction_type, payment_method, status
)
SELECT
    t.transaction_id, c.customer_key, p.product_key,
    TO_NUMBER(TO_CHAR(t.transaction_date::DATE, 'YYYYMMDD')) AS date_key,
    t.amount, t.quantity, t.discount_applied,
    ROUND(t.amount * (1 - COALESCE(t.discount_applied, 0) / 100), 2) AS net_amount,
    t.transaction_type, t.payment_method, t.status
FROM RAW.raw_transactions t
JOIN ANALYTICS.dim_customer c ON t.customer_id = c.customer_id
JOIN ANALYTICS.dim_product p ON t.product_id = p.product_id;

-- Load fact_customer_event
INSERT INTO ANALYTICS.fact_customer_event (
    event_id, customer_key, date_key,
    event_type, event_category, device_type, session_id, event_hour
)
SELECT
    e.event_id, c.customer_key,
    TO_NUMBER(TO_CHAR(e.event_timestamp::DATE, 'YYYYMMDD')) AS date_key,
    e.event_type, e.event_category, e.device_type, e.session_id,
    HOUR(e.event_timestamp::TIMESTAMP) AS event_hour
FROM RAW.raw_customer_events e
JOIN ANALYTICS.dim_customer c ON e.customer_id = c.customer_id;

-- Load fact_support_ticket
INSERT INTO ANALYTICS.fact_support_ticket (
    ticket_id, customer_key, created_date_key, resolved_date_key,
    resolution_time_hrs, satisfaction_score, category, priority, agent_id
)
SELECT
    t.ticket_id, c.customer_key,
    TO_NUMBER(TO_CHAR(t.created_date::DATE, 'YYYYMMDD')) AS created_date_key,
    TO_NUMBER(TO_CHAR(t.resolved_date::DATE, 'YYYYMMDD')) AS resolved_date_key,
    t.resolution_time_hrs, t.satisfaction_score, t.category, t.priority, t.agent_id
FROM RAW.raw_support_tickets t
JOIN ANALYTICS.dim_customer c ON t.customer_id = c.customer_id;

-- ============================================================
-- 3.4 Clustering Keys (Snowflake query optimization)
-- ============================================================

ALTER TABLE ANALYTICS.fact_transaction CLUSTER BY (customer_key, date_key);
ALTER TABLE ANALYTICS.fact_customer_event CLUSTER BY (customer_key, date_key);
ALTER TABLE ANALYTICS.fact_support_ticket CLUSTER BY (customer_key, created_date_key);
ALTER TABLE ANALYTICS.fact_churn_score CLUSTER BY (customer_key, score_date_key);

-- Verify row counts
SELECT 'dim_customer' AS table_name, COUNT(*) AS row_count FROM ANALYTICS.dim_customer
UNION ALL SELECT 'dim_product', COUNT(*) FROM ANALYTICS.dim_product
UNION ALL SELECT 'dim_date', COUNT(*) FROM ANALYTICS.dim_date
UNION ALL SELECT 'dim_channel', COUNT(*) FROM ANALYTICS.dim_channel
UNION ALL SELECT 'fact_transaction', COUNT(*) FROM ANALYTICS.fact_transaction
UNION ALL SELECT 'fact_customer_event', COUNT(*) FROM ANALYTICS.fact_customer_event
UNION ALL SELECT 'fact_support_ticket', COUNT(*) FROM ANALYTICS.fact_support_ticket;
