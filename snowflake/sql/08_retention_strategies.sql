-- ============================================================
-- Section 8: Retention Strategy Tables
-- RFM segmentation and campaign tracking
-- ============================================================

USE SCHEMA CHURN_ANALYTICS.ANALYTICS;

-- ============================================================
-- 8.1 Retention Intervention Tracking
-- ============================================================

CREATE OR REPLACE TABLE ANALYTICS.retention_interventions (
    intervention_id     VARCHAR(50),
    customer_key        INTEGER,
    intervention_date   DATE,
    intervention_type   VARCHAR(100),
    risk_tier_at_time   VARCHAR(20),
    offer_made          VARCHAR(200),
    outcome             VARCHAR(50),
    outcome_date        DATE,
    revenue_saved       DECIMAL(12,2),
    cost                DECIMAL(10,2),
    roi                 DECIMAL(10,2)
);

-- Campaign effectiveness summary
CREATE OR REPLACE VIEW ANALYTICS.v_retention_effectiveness AS
SELECT
    intervention_type,
    risk_tier_at_time,
    COUNT(*) AS total_interventions,
    SUM(CASE WHEN outcome = 'retained' THEN 1 ELSE 0 END) AS retained_count,
    ROUND(SUM(CASE WHEN outcome = 'retained' THEN 1 ELSE 0 END)::FLOAT /
          NULLIF(COUNT(*), 0) * 100, 1) AS retention_rate_pct,
    ROUND(SUM(COALESCE(revenue_saved, 0)), 0) AS total_revenue_saved,
    ROUND(SUM(COALESCE(cost, 0)), 0) AS total_cost,
    ROUND(SUM(COALESCE(revenue_saved, 0)) / NULLIF(SUM(COALESCE(cost, 0)), 0), 2) AS overall_roi
FROM ANALYTICS.retention_interventions
WHERE outcome != 'pending'
GROUP BY intervention_type, risk_tier_at_time
ORDER BY overall_roi DESC;
