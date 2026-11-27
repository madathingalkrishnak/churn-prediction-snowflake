-- ============================================================
-- Section 9: Monitoring & Optimization
-- Model performance tracking, data quality checks, and alerting
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.MONITORING;

-- ============================================================
-- 9.1 Model Performance Monitoring
-- ============================================================

CREATE OR REPLACE TABLE MONITORING.model_performance_log (
    evaluation_date     DATE,
    model_version       VARCHAR(50),
    total_predictions   INTEGER,
    true_positives      INTEGER,
    false_positives     INTEGER,
    true_negatives      INTEGER,
    false_negatives     INTEGER,
    accuracy            DECIMAL(5,4),
    precision_score     DECIMAL(5,4),
    recall_score        DECIMAL(5,4),
    f1_score            DECIMAL(5,4),
    auc_roc             DECIMAL(5,4)
);

-- Evaluate model against actual outcomes
CREATE OR REPLACE PROCEDURE MONITORING.evaluate_model_performance(evaluation_window_days INT)
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    eval_window INT DEFAULT evaluation_window_days;
BEGIN
    INSERT INTO MONITORING.model_performance_log
    WITH predictions AS (
        SELECT
            fcs.customer_key,
            fcs.churn_probability,
            fcs.churn_risk_tier,
            fcs.model_version,
            CASE WHEN fcs.churn_probability >= 0.5 THEN TRUE ELSE FALSE END AS predicted_churn
        FROM ANALYTICS.fact_churn_score fcs
        WHERE fcs.score_date_key >= TO_NUMBER(TO_CHAR(DATEADD(day, -:eval_window, CURRENT_DATE()), 'YYYYMMDD'))
        QUALIFY ROW_NUMBER() OVER (PARTITION BY fcs.customer_key ORDER BY fcs.score_date_key DESC) = 1
    ),
    actuals AS (
        SELECT
            customer_key,
            is_churned AS actual_churn
        FROM ANALYTICS.dim_customer
    )
    SELECT
        CURRENT_DATE() AS evaluation_date,
        p.model_version,
        COUNT(*) AS total_predictions,
        SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END) AS tp,
        SUM(CASE WHEN p.predicted_churn AND NOT a.actual_churn THEN 1 ELSE 0 END) AS fp,
        SUM(CASE WHEN NOT p.predicted_churn AND NOT a.actual_churn THEN 1 ELSE 0 END) AS tn,
        SUM(CASE WHEN NOT p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END) AS fn,
        ROUND((SUM(CASE WHEN p.predicted_churn = a.actual_churn THEN 1 ELSE 0 END))::FLOAT /
              NULLIF(COUNT(*), 0), 4),
        ROUND(SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
              NULLIF(SUM(CASE WHEN p.predicted_churn THEN 1 ELSE 0 END), 0), 4),
        ROUND(SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
              NULLIF(SUM(CASE WHEN a.actual_churn THEN 1 ELSE 0 END), 0), 4),
        ROUND(2.0 *
              (SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
               NULLIF(SUM(CASE WHEN p.predicted_churn THEN 1 ELSE 0 END), 0)) *
              (SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
               NULLIF(SUM(CASE WHEN a.actual_churn THEN 1 ELSE 0 END), 0)) /
              NULLIF(
                  (SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
                   NULLIF(SUM(CASE WHEN p.predicted_churn THEN 1 ELSE 0 END), 0)) +
                  (SUM(CASE WHEN p.predicted_churn AND a.actual_churn THEN 1 ELSE 0 END)::FLOAT /
                   NULLIF(SUM(CASE WHEN a.actual_churn THEN 1 ELSE 0 END), 0))
              , 0), 4),
        NULL  -- AUC placeholder
    FROM predictions p
    JOIN actuals a ON p.customer_key = a.customer_key;

    RETURN 'Model evaluation complete for window: ' || :evaluation_window_days || ' days';
END;
$$;

-- ============================================================
-- 9.2 Data Quality Monitoring
-- ============================================================

CREATE OR REPLACE PROCEDURE MONITORING.run_data_quality_checks()
RETURNS TABLE(check_name VARCHAR, status VARCHAR, detail VARCHAR)
LANGUAGE SQL
AS
$$
DECLARE
    res RESULTSET;
BEGIN
    res := (
        SELECT 'row_count_customers' AS check_name,
               CASE WHEN COUNT(*) BETWEEN 4000 AND 10000 THEN 'PASS' ELSE 'FAIL' END AS status,
               'Count: ' || COUNT(*) AS detail
        FROM ANALYTICS.dim_customer

        UNION ALL

        SELECT 'null_customer_id',
               CASE WHEN SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END) = 0 THEN 'PASS' ELSE 'FAIL' END,
               'Nulls: ' || SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END)
        FROM ANALYTICS.dim_customer

        UNION ALL

        SELECT 'orphaned_transactions',
               CASE WHEN COUNT(*) = 0 THEN 'PASS' ELSE 'FAIL' END,
               'Orphans: ' || COUNT(*)
        FROM ANALYTICS.fact_transaction ft
        LEFT JOIN ANALYTICS.dim_customer dc ON ft.customer_key = dc.customer_key
        WHERE dc.customer_key IS NULL

        UNION ALL

        SELECT 'churn_rate_range',
               CASE
                   WHEN (SUM(CASE WHEN is_churned THEN 1 ELSE 0 END)::FLOAT / COUNT(*))
                        BETWEEN 0.10 AND 0.50
                   THEN 'PASS' ELSE 'WARNING'
               END,
               'Churn rate: ' || ROUND(SUM(CASE WHEN is_churned THEN 1 ELSE 0 END)::FLOAT / COUNT(*) * 100, 2) || '%'
        FROM ANALYTICS.dim_customer

        UNION ALL

        SELECT 'feature_freshness',
               CASE
                   WHEN DATEDIFF(hour, MAX(load_timestamp), CURRENT_TIMESTAMP()) < 48
                   THEN 'PASS' ELSE 'WARNING'
               END,
               'Last refresh: ' || MAX(load_timestamp)
        FROM ANALYTICS.dim_customer
    );

    RETURN TABLE(res);
END;
$$;

-- Run data quality checks
CALL MONITORING.run_data_quality_checks();

-- ============================================================
-- 9.3 Daily Health Check with Alerting
-- ============================================================

CREATE OR REPLACE TABLE MONITORING.alert_log (
    alert_time      TIMESTAMP_NTZ,
    alert_type      VARCHAR(100),
    message         VARCHAR(1000),
    acknowledged    BOOLEAN DEFAULT FALSE
);

CREATE OR REPLACE TASK MONITORING.daily_health_check
  WAREHOUSE = LOAD_WH
  SCHEDULE = 'USING CRON 0 7 * * * America/New_York'  -- Daily at 7 AM ET
AS
BEGIN
    LET current_rate FLOAT;
    LET baseline_rate FLOAT := 0.25;

    SELECT SUM(CASE WHEN is_churned THEN 1 ELSE 0 END)::FLOAT / COUNT(*)
    INTO :current_rate
    FROM ANALYTICS.dim_customer;

    IF (:current_rate > :baseline_rate * 1.5) THEN
        INSERT INTO MONITORING.alert_log (alert_time, alert_type, message)
        VALUES (CURRENT_TIMESTAMP(), 'CHURN_SPIKE',
                'Churn rate ' || ROUND(:current_rate * 100, 1) || '% exceeds 1.5x baseline');
    END IF;
END;

ALTER TASK MONITORING.daily_health_check RESUME;
