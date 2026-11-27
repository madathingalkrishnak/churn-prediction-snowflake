-- ============================================================
-- Section 6: Model Deployment as Snowflake UDF
-- Deploy trained XGBoost model as a SQL-callable function
-- ============================================================

USE WAREHOUSE ML_WH;
USE SCHEMA CHURN_ANALYTICS.ML;

CREATE OR REPLACE FUNCTION ML.predict_churn(
    AGE FLOAT, MONTHLY_CHARGE FLOAT, CONTRACT_LENGTH FLOAT,
    TENURE_DAYS FLOAT, PLAN_TYPE_ENCODED FLOAT, CONTRACT_TYPE_ENCODED FLOAT,
    PAYMENT_METHOD_ENCODED FLOAT, TOTAL_TRANSACTIONS FLOAT, TOTAL_PURCHASES FLOAT,
    TOTAL_REFUNDS FLOAT, TOTAL_REVENUE FLOAT, AVG_TRANSACTION_AMOUNT FLOAT,
    STDDEV_TRANSACTION_AMOUNT FLOAT, DAYS_SINCE_LAST_TRANSACTION FLOAT,
    TRANSACTIONS_PER_MONTH FLOAT, REVENUE_LAST_90D FLOAT, REVENUE_PRIOR_90D FLOAT,
    REVENUE_TREND_RATIO FLOAT, REFUND_RATE FLOAT, UNIQUE_PRODUCTS_PURCHASED FLOAT,
    AVG_DISCOUNT_RATE FLOAT, PCT_TRANSACTIONS_WITH_DISCOUNT FLOAT,
    TOTAL_EVENTS FLOAT, ACTIVE_DAYS FLOAT, TOTAL_LOGINS FLOAT,
    TOTAL_FEATURE_USES FLOAT, DAYS_SINCE_LAST_ACTIVITY FLOAT,
    ACTIVE_DAYS_PER_MONTH FLOAT, AVG_EVENTS_PER_SESSION FLOAT,
    TOTAL_SESSIONS FLOAT, DEVICE_TYPES_USED FLOAT,
    EVENTS_LAST_30D FLOAT, EVENTS_PRIOR_30D FLOAT,
    ENGAGEMENT_TREND_RATIO FLOAT, TOTAL_TICKETS FLOAT,
    AVG_RESOLUTION_TIME FLOAT, AVG_CSAT_SCORE FLOAT, MIN_CSAT_SCORE FLOAT,
    HIGH_PRIORITY_TICKETS FLOAT, COMPLAINT_COUNT FLOAT,
    BILLING_TICKETS FLOAT, TICKETS_LAST_90D FLOAT,
    ESTIMATED_CLV FLOAT, ENGAGEMENT_SCORE FLOAT, SUPPORT_HEALTH_SCORE FLOAT
)
RETURNS VARIANT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('pandas', 'numpy', 'scikit-learn', 'xgboost', 'joblib')
IMPORTS = ('@ML.model_stage/churn_model.joblib', '@ML.model_stage/feature_cols.json')
HANDLER = 'predict'
AS
$$
import pandas as pd
import numpy as np
import joblib
import json
import os
import sys

# Load model once at initialization
IMPORT_DIR = sys._xoptions.get("snowflake_import_directory", "/tmp")
model = joblib.load(os.path.join(IMPORT_DIR, 'churn_model.joblib'))

with open(os.path.join(IMPORT_DIR, 'feature_cols.json'), 'r') as f:
    feature_cols = json.load(f)

def predict(
    age, monthly_charge, contract_length, tenure_days,
    plan_type_encoded, contract_type_encoded, payment_method_encoded,
    total_transactions, total_purchases, total_refunds,
    total_revenue, avg_transaction_amount, stddev_transaction_amount,
    days_since_last_transaction, transactions_per_month,
    revenue_last_90d, revenue_prior_90d, revenue_trend_ratio,
    refund_rate, unique_products_purchased, avg_discount_rate,
    pct_transactions_with_discount, total_events, active_days,
    total_logins, total_feature_uses, days_since_last_activity,
    active_days_per_month, avg_events_per_session, total_sessions,
    device_types_used, events_last_30d, events_prior_30d,
    engagement_trend_ratio, total_tickets, avg_resolution_time,
    avg_csat_score, min_csat_score, high_priority_tickets,
    complaint_count, billing_tickets, tickets_last_90d,
    estimated_clv, engagement_score, support_health_score
):
    features = pd.DataFrame([{
        'AGE': age or 0, 'MONTHLY_CHARGE': monthly_charge or 0,
        'CONTRACT_LENGTH': contract_length or 0, 'TENURE_DAYS': tenure_days or 0,
        'PLAN_TYPE_ENCODED': plan_type_encoded or 0,
        'CONTRACT_TYPE_ENCODED': contract_type_encoded or 0,
        'PAYMENT_METHOD_ENCODED': payment_method_encoded or 0,
        'TOTAL_TRANSACTIONS': total_transactions or 0,
        'TOTAL_PURCHASES': total_purchases or 0,
        'TOTAL_REFUNDS': total_refunds or 0,
        'TOTAL_REVENUE': total_revenue or 0,
        'AVG_TRANSACTION_AMOUNT': avg_transaction_amount or 0,
        'STDDEV_TRANSACTION_AMOUNT': stddev_transaction_amount or 0,
        'DAYS_SINCE_LAST_TRANSACTION': days_since_last_transaction or 9999,
        'TRANSACTIONS_PER_MONTH': transactions_per_month or 0,
        'REVENUE_LAST_90D': revenue_last_90d or 0,
        'REVENUE_PRIOR_90D': revenue_prior_90d or 0,
        'REVENUE_TREND_RATIO': revenue_trend_ratio or 0,
        'REFUND_RATE': refund_rate or 0,
        'UNIQUE_PRODUCTS_PURCHASED': unique_products_purchased or 0,
        'AVG_DISCOUNT_RATE': avg_discount_rate or 0,
        'PCT_TRANSACTIONS_WITH_DISCOUNT': pct_transactions_with_discount or 0,
        'TOTAL_EVENTS': total_events or 0,
        'ACTIVE_DAYS': active_days or 0,
        'TOTAL_LOGINS': total_logins or 0,
        'TOTAL_FEATURE_USES': total_feature_uses or 0,
        'DAYS_SINCE_LAST_ACTIVITY': days_since_last_activity or 9999,
        'ACTIVE_DAYS_PER_MONTH': active_days_per_month or 0,
        'AVG_EVENTS_PER_SESSION': avg_events_per_session or 0,
        'TOTAL_SESSIONS': total_sessions or 0,
        'DEVICE_TYPES_USED': device_types_used or 0,
        'EVENTS_LAST_30D': events_last_30d or 0,
        'EVENTS_PRIOR_30D': events_prior_30d or 0,
        'ENGAGEMENT_TREND_RATIO': engagement_trend_ratio or 0,
        'TOTAL_TICKETS': total_tickets or 0,
        'AVG_RESOLUTION_TIME': avg_resolution_time or 0,
        'AVG_CSAT_SCORE': avg_csat_score or 3,
        'MIN_CSAT_SCORE': min_csat_score or 3,
        'HIGH_PRIORITY_TICKETS': high_priority_tickets or 0,
        'COMPLAINT_COUNT': complaint_count or 0,
        'BILLING_TICKETS': billing_tickets or 0,
        'TICKETS_LAST_90D': tickets_last_90d or 0,
        'ESTIMATED_CLV': estimated_clv or 0,
        'ENGAGEMENT_SCORE': engagement_score or 0,
        'SUPPORT_HEALTH_SCORE': support_health_score or 0
    }])

    features = features[feature_cols]
    proba = model.predict_proba(features)[0][1]
    risk_score = int(round(proba * 100))

    if proba >= 0.75: risk_tier = 'Critical'
    elif proba >= 0.50: risk_tier = 'High'
    elif proba >= 0.25: risk_tier = 'Medium'
    else: risk_tier = 'Low'

    try:
        feature_importances = dict(zip(feature_cols, model.feature_importances_))
        sorted_features = sorted(feature_importances.items(), key=lambda x: x[1], reverse=True)
        top_factors = [{'feature': f[0], 'importance': round(float(f[1]), 4)} for f in sorted_features[:3]]
    except AttributeError:
        top_factors = []

    return {
        'churn_probability': round(float(proba), 4),
        'risk_score': risk_score,
        'risk_tier': risk_tier,
        'top_factors': top_factors
    }
$$;

-- Test the UDF
SELECT
    customer_id,
    ML.predict_churn(
        age, monthly_charge, contract_length, tenure_days,
        plan_type_encoded, contract_type_encoded, payment_method_encoded,
        total_transactions, total_purchases, total_refunds,
        total_revenue, avg_transaction_amount, stddev_transaction_amount,
        days_since_last_transaction, transactions_per_month,
        revenue_last_90d, revenue_prior_90d, revenue_trend_ratio,
        refund_rate, unique_products_purchased, avg_discount_rate,
        pct_transactions_with_discount, total_events, active_days,
        total_logins, total_feature_uses, days_since_last_activity,
        active_days_per_month, avg_events_per_session, total_sessions,
        device_types_used, events_last_30d, events_prior_30d,
        engagement_trend_ratio, total_tickets, avg_resolution_time,
        avg_csat_score, min_csat_score, high_priority_tickets,
        complaint_count, billing_tickets, tickets_last_90d,
        estimated_clv, engagement_score, support_health_score
    ) AS prediction
FROM ML.churn_features
LIMIT 5;
