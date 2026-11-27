-- ============================================================
-- Section 4: Feature Engineering
-- 40+ features across transaction, engagement, and support domains
-- ============================================================

USE WAREHOUSE ANALYTICS_WH;
USE SCHEMA CHURN_ANALYTICS.ML;

CREATE OR REPLACE TABLE ML.churn_features AS

WITH
-- Transaction features
txn_features AS (
    SELECT
        ft.customer_key,
        COUNT(ft.transaction_key)                              AS total_transactions,
        SUM(CASE WHEN ft.transaction_type = 'purchase' THEN 1 ELSE 0 END) AS total_purchases,
        SUM(CASE WHEN ft.transaction_type = 'refund' THEN 1 ELSE 0 END)   AS total_refunds,
        COALESCE(SUM(ft.net_amount), 0)                        AS total_revenue,
        COALESCE(AVG(ft.net_amount), 0)                        AS avg_transaction_amount,
        COALESCE(STDDEV(ft.net_amount), 0)                     AS stddev_transaction_amount,
        COALESCE(MAX(ft.net_amount), 0)                        AS max_transaction_amount,
        DATEDIFF(day, MAX(dd.full_date), CURRENT_DATE())       AS days_since_last_transaction,
        DATEDIFF(day, MIN(dd.full_date), MAX(dd.full_date))    AS transaction_span_days,
        CASE
            WHEN DATEDIFF(day, MIN(dd.full_date), MAX(dd.full_date)) > 0
            THEN COUNT(ft.transaction_key)::FLOAT /
                 NULLIF(DATEDIFF(day, MIN(dd.full_date), MAX(dd.full_date)), 0) * 30
            ELSE 0
        END                                                    AS transactions_per_month,
        SUM(CASE WHEN dd.full_date >= DATEADD(day, -90, CURRENT_DATE())
                 THEN ft.net_amount ELSE 0 END)                AS revenue_last_90d,
        SUM(CASE WHEN dd.full_date BETWEEN DATEADD(day, -180, CURRENT_DATE())
                 AND DATEADD(day, -91, CURRENT_DATE())
                 THEN ft.net_amount ELSE 0 END)                AS revenue_prior_90d,
        AVG(ft.discount_applied)                               AS avg_discount_rate,
        SUM(CASE WHEN ft.discount_applied > 0 THEN 1 ELSE 0 END)::FLOAT /
            NULLIF(COUNT(*), 0)                                AS pct_transactions_with_discount,
        SUM(CASE WHEN ft.transaction_type = 'refund' THEN 1 ELSE 0 END)::FLOAT /
            NULLIF(COUNT(*), 0)                                AS refund_rate,
        COUNT(DISTINCT ft.product_key)                         AS unique_products_purchased
    FROM ANALYTICS.fact_transaction ft
    JOIN ANALYTICS.dim_date dd ON ft.date_key = dd.date_key
    GROUP BY ft.customer_key
),

-- Engagement features
engagement_features AS (
    SELECT
        fe.customer_key,
        COUNT(fe.event_key)                                    AS total_events,
        COUNT(DISTINCT dd.full_date)                           AS active_days,
        SUM(CASE WHEN fe.event_type = 'login' THEN 1 ELSE 0 END)         AS total_logins,
        SUM(CASE WHEN fe.event_type = 'feature_use' THEN 1 ELSE 0 END)   AS total_feature_uses,
        SUM(CASE WHEN fe.event_type = 'page_view' THEN 1 ELSE 0 END)     AS total_page_views,
        DATEDIFF(day, MAX(dd.full_date), CURRENT_DATE())       AS days_since_last_activity,
        CASE
            WHEN DATEDIFF(day, MIN(dd.full_date), MAX(dd.full_date)) > 0
            THEN COUNT(DISTINCT dd.full_date)::FLOAT /
                 NULLIF(DATEDIFF(day, MIN(dd.full_date), MAX(dd.full_date)), 0) * 30
            ELSE 0
        END                                                    AS active_days_per_month,
        COUNT(fe.event_key)::FLOAT / NULLIF(COUNT(DISTINCT fe.session_id), 0)
                                                               AS avg_events_per_session,
        COUNT(DISTINCT fe.session_id)                          AS total_sessions,
        COUNT(DISTINCT fe.device_type)                         AS device_types_used,
        SUM(CASE WHEN dd.full_date >= DATEADD(day, -30, CURRENT_DATE())
                 THEN 1 ELSE 0 END)                            AS events_last_30d,
        SUM(CASE WHEN dd.full_date BETWEEN DATEADD(day, -60, CURRENT_DATE())
                 AND DATEADD(day, -31, CURRENT_DATE())
                 THEN 1 ELSE 0 END)                            AS events_prior_30d,
        MODE(fe.event_hour)                                    AS peak_usage_hour
    FROM ANALYTICS.fact_customer_event fe
    JOIN ANALYTICS.dim_date dd ON fe.date_key = dd.date_key
    GROUP BY fe.customer_key
),

-- Support features
support_features AS (
    SELECT
        fst.customer_key,
        COUNT(fst.ticket_key)                                  AS total_tickets,
        AVG(fst.resolution_time_hrs)                           AS avg_resolution_time,
        AVG(fst.satisfaction_score)                             AS avg_csat_score,
        MIN(fst.satisfaction_score)                             AS min_csat_score,
        SUM(CASE WHEN fst.priority IN ('high', 'critical') THEN 1 ELSE 0 END) AS high_priority_tickets,
        SUM(CASE WHEN fst.category = 'complaint' THEN 1 ELSE 0 END) AS complaint_count,
        SUM(CASE WHEN fst.category = 'billing' THEN 1 ELSE 0 END)   AS billing_tickets,
        DATEDIFF(day, MAX(dd.full_date), CURRENT_DATE())       AS days_since_last_ticket,
        SUM(CASE WHEN dd.full_date >= DATEADD(day, -90, CURRENT_DATE())
                 THEN 1 ELSE 0 END)                            AS tickets_last_90d
    FROM ANALYTICS.fact_support_ticket fst
    JOIN ANALYTICS.dim_date dd ON fst.created_date_key = dd.date_key
    GROUP BY fst.customer_key
)

-- Combine all features
SELECT
    dc.customer_key, dc.customer_id, dc.is_churned,
    dc.age, dc.plan_type, dc.monthly_charge, dc.contract_length, dc.tenure_days,

    -- Encoded categoricals
    CASE dc.plan_type WHEN 'Free' THEN 0 WHEN 'Basic' THEN 1 WHEN 'Pro' THEN 2 WHEN 'Enterprise' THEN 3 END AS plan_type_encoded,
    CASE dc.contract_type WHEN 'Month-to-Month' THEN 0 WHEN '6-Month' THEN 1 WHEN 'Annual' THEN 2 WHEN '2-Year' THEN 3 ELSE 0 END AS contract_type_encoded,
    CASE dc.payment_method WHEN 'Credit Card' THEN 0 WHEN 'Debit Card' THEN 1 WHEN 'Bank Transfer' THEN 2 WHEN 'PayPal' THEN 3 ELSE 0 END AS payment_method_encoded,

    -- Transaction features
    COALESCE(tf.total_transactions, 0) AS total_transactions,
    COALESCE(tf.total_purchases, 0) AS total_purchases,
    COALESCE(tf.total_refunds, 0) AS total_refunds,
    COALESCE(tf.total_revenue, 0) AS total_revenue,
    COALESCE(tf.avg_transaction_amount, 0) AS avg_transaction_amount,
    COALESCE(tf.stddev_transaction_amount, 0) AS stddev_transaction_amount,
    COALESCE(tf.days_since_last_transaction, 9999) AS days_since_last_transaction,
    COALESCE(tf.transactions_per_month, 0) AS transactions_per_month,
    COALESCE(tf.revenue_last_90d, 0) AS revenue_last_90d,
    COALESCE(tf.revenue_prior_90d, 0) AS revenue_prior_90d,
    CASE WHEN COALESCE(tf.revenue_prior_90d, 0) > 0
         THEN COALESCE(tf.revenue_last_90d, 0) / tf.revenue_prior_90d ELSE 0 END AS revenue_trend_ratio,
    COALESCE(tf.refund_rate, 0) AS refund_rate,
    COALESCE(tf.unique_products_purchased, 0) AS unique_products_purchased,
    COALESCE(tf.avg_discount_rate, 0) AS avg_discount_rate,
    COALESCE(tf.pct_transactions_with_discount, 0) AS pct_transactions_with_discount,

    -- Engagement features
    COALESCE(ef.total_events, 0) AS total_events,
    COALESCE(ef.active_days, 0) AS active_days,
    COALESCE(ef.total_logins, 0) AS total_logins,
    COALESCE(ef.total_feature_uses, 0) AS total_feature_uses,
    COALESCE(ef.days_since_last_activity, 9999) AS days_since_last_activity,
    COALESCE(ef.active_days_per_month, 0) AS active_days_per_month,
    COALESCE(ef.avg_events_per_session, 0) AS avg_events_per_session,
    COALESCE(ef.total_sessions, 0) AS total_sessions,
    COALESCE(ef.device_types_used, 0) AS device_types_used,
    COALESCE(ef.events_last_30d, 0) AS events_last_30d,
    COALESCE(ef.events_prior_30d, 0) AS events_prior_30d,
    CASE WHEN COALESCE(ef.events_prior_30d, 0) > 0
         THEN COALESCE(ef.events_last_30d, 0)::FLOAT / ef.events_prior_30d ELSE 0 END AS engagement_trend_ratio,

    -- Support features
    COALESCE(sf.total_tickets, 0) AS total_tickets,
    COALESCE(sf.avg_resolution_time, 0) AS avg_resolution_time,
    COALESCE(sf.avg_csat_score, 3) AS avg_csat_score,
    COALESCE(sf.min_csat_score, 3) AS min_csat_score,
    COALESCE(sf.high_priority_tickets, 0) AS high_priority_tickets,
    COALESCE(sf.complaint_count, 0) AS complaint_count,
    COALESCE(sf.billing_tickets, 0) AS billing_tickets,
    COALESCE(sf.tickets_last_90d, 0) AS tickets_last_90d,

    -- Composite scores
    COALESCE(tf.total_revenue, 0) + (dc.monthly_charge * 12) AS estimated_clv,
    (COALESCE(ef.active_days_per_month, 0) * 10 +
     COALESCE(ef.avg_events_per_session, 0) * 5 +
     COALESCE(ef.device_types_used, 0) * 3 +
     CASE WHEN COALESCE(ef.days_since_last_activity, 9999) < 7 THEN 20
          WHEN COALESCE(ef.days_since_last_activity, 9999) < 30 THEN 10
          ELSE 0 END) AS engagement_score,
    (COALESCE(sf.avg_csat_score, 3) * 20 -
     COALESCE(sf.complaint_count, 0) * 10 -
     COALESCE(sf.high_priority_tickets, 0) * 5 -
     LEAST(COALESCE(sf.avg_resolution_time, 0), 100) * 0.5) AS support_health_score

FROM ANALYTICS.dim_customer dc
LEFT JOIN txn_features tf ON dc.customer_key = tf.customer_key
LEFT JOIN engagement_features ef ON dc.customer_key = ef.customer_key
LEFT JOIN support_features sf ON dc.customer_key = sf.customer_key;

-- Verify feature table
SELECT COUNT(*) AS total_rows,
       SUM(CASE WHEN is_churned THEN 1 ELSE 0 END) AS churned,
       SUM(CASE WHEN NOT is_churned THEN 1 ELSE 0 END) AS retained,
       ROUND(SUM(CASE WHEN is_churned THEN 1 ELSE 0 END)::FLOAT / COUNT(*) * 100, 2) AS churn_rate_pct
FROM ML.churn_features;
