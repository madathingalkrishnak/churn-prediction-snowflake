-- ============================================================
-- Section 5: ML Model Training
-- Snowpark Python stored procedure that trains and compares
-- Logistic Regression, Random Forest, Gradient Boosting, and XGBoost
-- ============================================================

USE WAREHOUSE ML_WH;
USE SCHEMA CHURN_ANALYTICS.ML;

CREATE OR REPLACE PROCEDURE ML.train_churn_model()
RETURNS VARIANT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python', 'pandas', 'numpy', 'scikit-learn', 'xgboost', 'joblib')
HANDLER = 'train_model'
AS
$$
import pandas as pd
import numpy as np
from sklearn.model_selection import train_test_split, cross_val_score, StratifiedKFold
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import (
    classification_report, roc_auc_score, precision_recall_curve,
    confusion_matrix, f1_score, average_precision_score
)
from sklearn.ensemble import RandomForestClassifier, GradientBoostingClassifier
from xgboost import XGBClassifier
from sklearn.linear_model import LogisticRegression
import joblib
import json
import os

def train_model(session):
    # Load feature data
    rows = session.table('ML.CHURN_FEATURES').collect()
    df = pd.DataFrame([row.as_dict() for row in rows])

    # Exclude non-feature columns AND leaky features
    exclude_cols = [
        'CUSTOMER_KEY', 'CUSTOMER_ID', 'IS_CHURNED', 'PLAN_TYPE',
        'DAYS_SINCE_LAST_TRANSACTION', 'DAYS_SINCE_LAST_ACTIVITY',
        'EVENTS_LAST_30D', 'EVENTS_PRIOR_30D',
        'REVENUE_LAST_90D', 'REVENUE_PRIOR_90D',
        'REVENUE_TREND_RATIO', 'ENGAGEMENT_TREND_RATIO',
        'TICKETS_LAST_90D', 'TENURE_DAYS',
    ]

    feature_cols = [col for col in df.columns if col not in exclude_cols
                    and df[col].dtype in ['int64', 'float64', 'int32', 'float32']]

    X = df[feature_cols].fillna(0)
    y = df['IS_CHURNED'].astype(int)

    # Class imbalance ratio
    class_dist = y.value_counts()
    imbalance_ratio = class_dist[0] / class_dist[1] if 1 in class_dist.values else 1

    # Train-test split
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.2, random_state=42, stratify=y
    )

    # Feature scaling (for logistic regression)
    scaler = StandardScaler()
    X_train_scaled = pd.DataFrame(scaler.fit_transform(X_train), columns=feature_cols, index=X_train.index)
    X_test_scaled = pd.DataFrame(scaler.transform(X_test), columns=feature_cols, index=X_test.index)

    # Train multiple models
    models = {
        'logistic_regression': LogisticRegression(class_weight='balanced', max_iter=1000, random_state=42),
        'random_forest': RandomForestClassifier(
            n_estimators=100, max_depth=5, min_samples_split=20, min_samples_leaf=10,
            class_weight='balanced', random_state=42, n_jobs=-1
        ),
        'gradient_boosting': GradientBoostingClassifier(
            n_estimators=100, max_depth=3, learning_rate=0.05,
            subsample=0.8, min_samples_leaf=20, random_state=42
        ),
        'xgboost': XGBClassifier(
            n_estimators=100, max_depth=3, learning_rate=0.05,
            subsample=0.8, colsample_bytree=0.8,
            scale_pos_weight=imbalance_ratio, random_state=42,
            eval_metric='logloss', use_label_encoder=False
        )
    }

    results = {}
    best_model_name = None
    best_auc = 0

    for name, model in models.items():
        if name == 'logistic_regression':
            model.fit(X_train_scaled, y_train)
            y_pred = model.predict(X_test_scaled)
            y_proba = model.predict_proba(X_test_scaled)[:, 1]
        else:
            model.fit(X_train, y_train)
            y_pred = model.predict(X_test)
            y_proba = model.predict_proba(X_test)[:, 1]

        auc = roc_auc_score(y_test, y_proba)
        f1 = f1_score(y_test, y_pred)
        avg_precision = average_precision_score(y_test, y_proba)

        cv = StratifiedKFold(n_splits=5, shuffle=True, random_state=42)
        if name == 'logistic_regression':
            cv_scores = cross_val_score(model, X_train_scaled, y_train, cv=cv, scoring='roc_auc')
        else:
            cv_scores = cross_val_score(model, X_train, y_train, cv=cv, scoring='roc_auc')

        results[name] = {
            'auc_roc': round(float(auc), 4),
            'f1_score': round(float(f1), 4),
            'avg_precision': round(float(avg_precision), 4),
            'cv_auc_mean': round(float(cv_scores.mean()), 4),
            'cv_auc_std': round(float(cv_scores.std()), 4)
        }

        if auc > best_auc:
            best_auc = auc
            best_model_name = name

    # Feature importances from best model
    best_model = models[best_model_name]
    if best_model_name == 'logistic_regression':
        importances = np.abs(best_model.coef_[0])
    else:
        importances = best_model.feature_importances_

    feature_importance = pd.DataFrame({
        'feature': feature_cols, 'importance': importances
    }).sort_values('importance', ascending=False)

    top_features = feature_importance.head(15).to_dict('records')

    # Save model artifacts to Snowflake stage
    stage_path = '/tmp/'
    joblib.dump(best_model, f'{stage_path}churn_model.joblib')
    joblib.dump(scaler, f'{stage_path}scaler.joblib')

    with open(f'{stage_path}feature_cols.json', 'w') as f:
        json.dump(feature_cols, f)

    with open(f'{stage_path}model_metadata.json', 'w') as f:
        json.dump({
            'best_model': best_model_name,
            'feature_count': len(feature_cols),
            'training_rows': len(X_train),
            'test_rows': len(X_test),
            'class_distribution': {
                'churned': int(y.sum()),
                'retained': int(len(y) - y.sum()),
                'churn_rate': round(float(y.mean()), 4)
            }
        }, f)

    session.sql("CREATE OR REPLACE STAGE ML.model_stage").collect()
    session.file.put(f'{stage_path}churn_model.joblib', '@ML.model_stage', auto_compress=False, overwrite=True)
    session.file.put(f'{stage_path}scaler.joblib', '@ML.model_stage', auto_compress=False, overwrite=True)
    session.file.put(f'{stage_path}feature_cols.json', '@ML.model_stage', auto_compress=False, overwrite=True)
    session.file.put(f'{stage_path}model_metadata.json', '@ML.model_stage', auto_compress=False, overwrite=True)

    # Save feature importances to table
    session.sql("CREATE OR REPLACE TABLE ML.FEATURE_IMPORTANCE (FEATURE_NAME VARCHAR, IMPORTANCE FLOAT, RANK INTEGER)").collect()
    fi_values = []
    for idx, row in feature_importance.iterrows():
        fname = str(row['feature']).replace("'", "''")
        imp = float(row['importance'])
        fi_values.append(f"('{fname}', {imp}, {idx + 1})")
    fi_sql = f"INSERT INTO ML.FEATURE_IMPORTANCE SELECT * FROM VALUES {', '.join(fi_values)}"
    session.sql(fi_sql).collect()

    # Save evaluation results
    session.sql("""CREATE OR REPLACE TABLE ML.MODEL_EVALUATION
        (MODEL_NAME VARCHAR, AUC_ROC FLOAT, F1_SCORE FLOAT,
         AVG_PRECISION FLOAT, CV_AUC_MEAN FLOAT, CV_AUC_STD FLOAT, IS_BEST BOOLEAN)""").collect()
    eval_values = []
    for model_name, metrics in results.items():
        is_best = "TRUE" if model_name == best_model_name else "FALSE"
        eval_values.append(
            f"('{model_name}', {metrics['auc_roc']}, {metrics['f1_score']}, "
            f"{metrics['avg_precision']}, {metrics['cv_auc_mean']}, {metrics['cv_auc_std']}, {is_best})"
        )
    eval_sql = f"INSERT INTO ML.MODEL_EVALUATION SELECT * FROM VALUES {', '.join(eval_values)}"
    session.sql(eval_sql).collect()

    return {
        'status': 'success',
        'best_model': best_model_name,
        'results': results,
        'top_features': top_features[:10]
    }
$$;

-- Run model training
CALL ML.train_churn_model();

-- View results
SELECT * FROM ML.MODEL_EVALUATION ORDER BY AUC_ROC DESC;
SELECT * FROM ML.FEATURE_IMPORTANCE ORDER BY RANK LIMIT 15;
