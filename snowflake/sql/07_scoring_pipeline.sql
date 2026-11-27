-- ============================================================
-- Section 7: Churn Risk Scoring Pipeline
-- Batch scoring, automation with Tasks, and analytics views
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.ML;

-- ============================================================
-- 7.1 Batch Scoring Procedure
-- ============================================================

CREATE OR REPLACE PROCEDURE ML.run_scoring_pipeline(model_version VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
DECLARE
    run_id VARCHAR;
    scored_count INTEGER;
BEGIN
    -- Generate a stable run ID at the start
    run_id := 'RUN-' || TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD-HH24MISS');

    -- Score all customers using the UDF
    CREATE OR REPLACE TEMPORARY TABLE ML.temp_scores AS
    SELECT
        cf.customer_key,
        TO_NUMBER(TO_CHAR(CURRENT_DATE(), 'YYYYMMDD')) AS score_date_key,
        ML.predict_churn(
            cf.age, cf.monthly_charge, cf.contract_length, cf.tenure_days,
            cf.plan_type_encoded, cf.contract_type_encoded, cf.payment_method_encoded,
            cf.total_transactions, cf.total_purchases, cf.total_refunds,
            cf.total_revenue, cf.avg_transaction_amount, cf.stddev_transaction_amount,
            cf.days_since_last_transaction, cf.transactions_per_month,
            cf.revenue_last_90d, cf.revenue_prior_90d, cf.revenue_trend_ratio,
            cf.refund_rate, cf.unique_products_purchased, cf.avg_discount_rate,
            cf.pct_transactions_with_discount, cf.total_events, cf.active_days,
            cf.total_logins, cf.total_feature_uses, cf.days_since_last_activity,
            cf.active_days_per_month, cf.avg_events_per_session, cf.total_sessions,
            cf.device_types_used, cf.events_last_30d, cf.events_prior_30d,
            cf.engagement_trend_ratio, cf.total_tickets, cf.avg_resolution_time,
            cf.avg_csat_score, cf.min_csat_score, cf.high_priority_tickets,
            cf.complaint_count, cf.billing_tickets, cf.tickets_last_90d,
            cf.estimated_clv, cf.engagement_score, cf.support_health_score
        ) AS prediction
    FROM ML.churn_features cf;

    -- Insert scores into the fact table
    INSERT INTO ANALYTICS.fact_churn_score (
        customer_key, score_date_key, churn_probability, churn_risk_tier,
        risk_score, model_version, scoring_run_id,
        top_factor_1, top_factor_1_value,
        top_factor_2, top_factor_2_value,
        top_factor_3, top_factor_3_value
    )
    SELECT
        customer_key, score_date_key,
        prediction:churn_probability::DECIMAL(5,4),
        prediction:risk_tier::VARCHAR,
        prediction:risk_score::INTEGER,
        :model_version,
        :run_id,
        prediction:top_factors[0]:feature::VARCHAR,
        prediction:top_factors[0]:importance::DECIMAL(10,4),
        prediction:top_factors[1]:feature::VARCHAR,
        prediction:top_factors[1]:importance::DECIMAL(10,4),
        prediction:top_factors[2]:feature::VARCHAR,
        prediction:top_factors[2]:importance::DECIMAL(10,4)
    FROM ML.temp_scores;

    -- Get count and clean up
    SELECT COUNT(*) INTO :scored_count
    FROM ANALYTICS.fact_churn_score
    WHERE scoring_run_id = :run_id;

    DROP TABLE IF EXISTS ML.temp_scores;

    RETURN 'Scoring complete. Scored ' || :scored_count || ' customers (Run ID: ' || :run_id || ')';
END;
$$;

-- Run the scoring pipeline
CALL ML.run_scoring_pipeline('xgboost_v1.0');

-- ============================================================
-- 7.2 Automate with Snowflake Tasks
-- ============================================================

CREATE OR REPLACE TASK ML.weekly_churn_scoring
  WAREHOUSE = ML_WH
  SCHEDULE = 'USING CRON 0 6 * * 1 America/New_York'  -- Every Monday 6 AM ET
AS
  CALL ML.run_scoring_pipeline('xgboost_v1.0');

ALTER TASK ML.weekly_churn_scoring RESUME;

-- Check task history
SELECT *
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
    TASK_NAME => 'WEEKLY_CHURN_SCORING',
    SCHEDULED_TIME_RANGE_START => DATEADD(day, -7, CURRENT_TIMESTAMP())
))
ORDER BY SCHEDULED_TIME DESC;

-- ============================================================
-- 7.3 Analytics-Ready Views for Tableau
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.ANALYTICS;

-- Main view: Latest churn scores with customer details
CREATE OR REPLACE VIEW ANALYTICS.v_customer_churn_analysis AS
WITH latest_scores AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY customer_key ORDER BY score_date_key DESC) AS rn
    FROM ANALYTICS.fact_churn_score
)
SELECT
    dc.customer_key, dc.customer_id, dc.customer_name,
    dc.city, dc.state, dc.age, dc.age_group, dc.gender,
    dc.income_bracket, dc.acquisition_channel, dc.plan_type,
    dc.monthly_charge, dc.contract_type, dc.contract_length,
    dc.payment_method, dc.signup_date, dc.tenure_days,
    dc.tenure_bucket, dc.is_churned, dc.churn_date, dc.churn_reason,
    ls.churn_probability, ls.churn_risk_tier, ls.risk_score,
    ls.model_version, ls.top_factor_1, ls.top_factor_2, ls.top_factor_3,
    cf.total_transactions, cf.total_revenue, cf.avg_transaction_amount,
    cf.days_since_last_transaction, cf.revenue_trend_ratio,
    cf.total_events, cf.active_days, cf.days_since_last_activity,
    cf.engagement_trend_ratio, cf.engagement_score,
    cf.total_tickets, cf.avg_csat_score, cf.complaint_count,
    cf.support_health_score, cf.estimated_clv,
    CASE
        WHEN ls.churn_risk_tier IN ('High', 'Critical') THEN cf.estimated_clv
        ELSE 0
    END AS revenue_at_risk,
    CASE
        WHEN ls.churn_risk_tier = 'Critical' THEN 'Immediate personal outreach'
        WHEN ls.churn_risk_tier = 'High' THEN 'Targeted retention campaign'
        WHEN ls.churn_risk_tier = 'Medium' THEN 'Proactive engagement'
        ELSE 'Standard nurture'
    END AS recommended_action
FROM ANALYTICS.dim_customer dc
LEFT JOIN latest_scores ls ON dc.customer_key = ls.customer_key AND ls.rn = 1
LEFT JOIN ML.churn_features cf ON dc.customer_key = cf.customer_key;

-- Summary view for executive dashboard
CREATE OR REPLACE VIEW ANALYTICS.v_churn_summary AS
SELECT
    churn_risk_tier,
    COUNT(*) AS customer_count,
    ROUND(AVG(churn_probability) * 100, 1) AS avg_churn_probability_pct,
    ROUND(SUM(estimated_clv), 0) AS total_clv_at_risk,
    ROUND(AVG(tenure_days), 0) AS avg_tenure_days,
    ROUND(AVG(engagement_score), 1) AS avg_engagement_score,
    ROUND(AVG(avg_csat_score), 2) AS avg_csat,
    ROUND(AVG(total_tickets), 1) AS avg_support_tickets
FROM ANALYTICS.v_customer_churn_analysis
WHERE churn_risk_tier IS NOT NULL
GROUP BY churn_risk_tier
ORDER BY
    CASE churn_risk_tier
        WHEN 'Critical' THEN 1 WHEN 'High' THEN 2
        WHEN 'Medium' THEN 3 WHEN 'Low' THEN 4
    END;

-- Churn trend over time
CREATE OR REPLACE VIEW ANALYTICS.v_churn_trend AS
SELECT
    dd.year_month, dd.year, dd.month_number,
    COUNT(CASE WHEN dc.is_churned AND dd.full_date = dc.churn_date THEN 1 END) AS churned_customers,
    COUNT(CASE WHEN dd.full_date = dc.signup_date THEN 1 END) AS new_customers,
    COUNT(DISTINCT CASE WHEN dc.signup_date <= dd.full_date
                        AND (dc.churn_date IS NULL OR dc.churn_date > dd.full_date)
                   THEN dc.customer_key END) AS active_customers
FROM ANALYTICS.dim_date dd
CROSS JOIN ANALYTICS.dim_customer dc
WHERE dd.full_date BETWEEN '2022-01-01' AND CURRENT_DATE()
  AND dd.day_of_month = 1
GROUP BY dd.year_month, dd.year, dd.month_number
ORDER BY dd.year_month;
