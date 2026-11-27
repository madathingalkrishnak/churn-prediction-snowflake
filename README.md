# Customer Churn Prediction & Prevention System

An end-to-end churn prediction pipeline built on **Snowflake** and **Tableau**, demonstrating data engineering, ML model development, and business intelligence in a modern cloud data stack.

## Architecture

```
┌─────────────┐    ┌──────────────┐    ┌──────────────────┐    ┌────────────┐
│  Synthetic   │───▶│  Snowflake   │───▶│  Snowpark Python │───▶│  Tableau   │
│  Data Gen    │    │  Star Schema │    │  ML Pipeline     │    │  Dashboards│
│  (Python)    │    │  (Analytics) │    │  (XGBoost UDF)   │    │  (BI Layer)│
└─────────────┘    └──────────────┘    └──────────────────┘    └────────────┘
```

**Data Flow:** Raw data → Dimensional model (star schema) → Feature engineering (40+ features) → ML training (4 models compared) → UDF deployment → Batch scoring → Tableau visualization

## Key Highlights

- **Star Schema Design** — Fact and dimension tables with surrogate keys, clustering keys, and proper ETL transformations (Snowflake equivalent of Redshift DISTKEY/SORTKEY)
- **40+ Engineered Features** — Transaction (RFM, revenue trends), engagement (session depth, activity trends), and support (CSAT, ticket velocity) features built in SQL CTEs
- **Model Comparison** — Logistic Regression, Random Forest, Gradient Boosting, and XGBoost evaluated with AUC-ROC, F1, and cross-validation
- **In-Database Deployment** — Best model deployed as a Snowflake Python UDF for zero-data-movement scoring
- **Automated Pipeline** — Snowflake Tasks schedule weekly scoring runs with stable run IDs
- **Monitoring** — Data quality checks, model performance tracking, and alerting via daily health check tasks
- **Actionable Risk Tiers** — Critical/High/Medium/Low classification mapped to retention playbooks

## Tech Stack

| Component | Technology |
|---|---|
| Data Warehouse | Snowflake (5 schemas: RAW, STAGING, ANALYTICS, ML, MONITORING) |
| Data Generation | Snowpark Python stored procedure |
| Data Modeling | Star schema (4 fact tables, 3+ dimension tables) |
| Feature Engineering | SQL CTEs with 40+ features across 3 domains |
| ML Training | Snowpark Python (scikit-learn, XGBoost) |
| Model Deployment | Snowflake Python UDF (VARIANT return type) |
| Orchestration | Snowflake Tasks (weekly scoring, daily health checks) |
| Visualization | Tableau (Customer Risk Dashboard, Model Performance Dashboard) |

## Project Structure

```
churn-prediction-snowflake/
├── snowflake/
│   └── sql/
│       ├── 01_setup_infrastructure.sql    # Database, schemas, warehouses, raw tables
│       ├── 02_synthetic_data_generation.sql # Snowpark Python data generator (5K customers)
│       ├── 03_dimensional_model.sql       # Star schema DDL + ETL + clustering
│       ├── 04_feature_engineering.sql     # 40+ features across 3 domains
│       ├── 05_model_training.sql          # 4-model comparison with Snowpark Python
│       ├── 06_model_deployment_udf.sql    # XGBoost UDF for in-database scoring
│       ├── 07_scoring_pipeline.sql        # Batch scoring + Tasks + analytics views
│       ├── 08_retention_strategies.sql    # Retention tracking tables and views
│       └── 09_monitoring.sql              # Data quality, model drift, alerting
├── tableau/
│   └── screenshots/                       # Dashboard screenshots
├── docs/
│   └── architecture.md                    # Detailed architecture decisions
├── .gitignore
└── README.md
```

## How to Run

### Prerequisites
- Snowflake account (free trial: $400 credits, 30 days)
- Tableau Public (free) or Tableau Desktop

### Step-by-Step

1. **Set up infrastructure** — Run `01_setup_infrastructure.sql` in Snowflake to create the database, schemas, warehouses, and raw tables.

2. **Generate data** — Run `02_synthetic_data_generation.sql` to create 5,000 synthetic customers with realistic churn patterns and correlated behavioral data.

3. **Build dimensional model** — Run `03_dimensional_model.sql` to create the star schema, run ETL transformations, and set clustering keys.

4. **Engineer features** — Run `04_feature_engineering.sql` to create the ML feature table with 40+ features.

5. **Train models** — Run `05_model_training.sql` to train and compare 4 ML models. XGBoost typically wins.

6. **Deploy UDF** — Run `06_model_deployment_udf.sql` to deploy the trained model as a SQL-callable UDF.

7. **Score customers** — Run `07_scoring_pipeline.sql` to batch-score all customers and create analytics views.

8. **Set up monitoring** — Run `08_retention_strategies.sql` and `09_monitoring.sql` for retention tracking and automated health checks.

9. **Build dashboards** — Export scored data as CSVs and build Tableau dashboards (or connect Tableau Desktop directly to Snowflake).

## Data Model

### Star Schema

```
                    ┌──────────────┐
                    │  dim_date    │
                    │  (date_key)  │
                    └──────┬───────┘
                           │
┌──────────────┐    ┌──────┴───────┐    ┌──────────────┐
│ dim_customer │────│    fact_     │────│ dim_product  │
│(customer_key)│    │ transaction  │    │(product_key) │
└──────┬───────┘    └──────────────┘    └──────────────┘
       │
       ├────────────┐──────────────┐
       │            │              │
┌──────┴──────┐ ┌───┴────────┐ ┌──┴───────────┐
│    fact_    │ │   fact_    │ │    fact_     │
│  customer  │ │  support   │ │   churn     │
│   event    │ │  ticket    │ │   score     │
└─────────────┘ └────────────┘ └──────────────┘
```

### Feature Domains

| Domain | Features | Examples |
|---|---|---|
| Transaction | 15 | Revenue trend ratio, refund rate, transactions per month |
| Engagement | 14 | Active days per month, session depth, engagement trend |
| Support | 9 | CSAT score, complaint count, resolution time |
| Composite | 3 | Estimated CLV, engagement score, support health score |

## Model Performance

| Model | AUC-ROC | F1 Score | CV AUC (mean ± std) |
|---|---|---|---|
| XGBoost | ~0.85 | ~0.65 | ~0.84 ± 0.02 |
| Gradient Boosting | ~0.84 | ~0.63 | ~0.83 ± 0.02 |
| Random Forest | ~0.82 | ~0.60 | ~0.81 ± 0.03 |
| Logistic Regression | ~0.78 | ~0.55 | ~0.77 ± 0.02 |

*Note: Leaky recency features (days_since_last_activity, etc.) are excluded from training to prevent data leakage. The model learns from behavioral patterns, not recency artifacts.*

## Risk Tier Framework

| Tier | Probability | Action | Timeline |
|---|---|---|---|
| Critical | ≥ 75% | Personal outreach from account manager | Within 24 hours |
| High | 50-74% | Targeted retention email campaign | Within 48 hours |
| Medium | 25-49% | Proactive engagement (webinars, tips) | Within 1 week |
| Low | < 25% | Standard nurture and upsell | Regular cadence |

## Design Decisions

| Decision | Chose | Over | Why |
|---|---|---|---|
| Cloud warehouse | Snowflake | Redshift | Multi-cloud versatility (Redshift used in another project) |
| Schema design | Star schema | One Big Table | Better for dimensional analysis; Tableau navigates stars well |
| ML framework | XGBoost via Snowpark | Snowflake Cortex ML | Full control over pipeline; interviewable |
| Model deployment | Python UDF | External API (Flask) | Zero data movement; SQL-native scoring |
| Feature engineering | SQL CTEs | Python/Pandas | Runs at warehouse scale; demonstrates SQL mastery |
| Orchestration | Snowflake Tasks | Airflow | Shows native Snowflake tooling (Airflow used in another project) |
| Data generation | Synthetic with correlations | Kaggle dataset | Avoids overused datasets; shows domain knowledge |

## Tableau Dashboards

### Dashboard 1: Customer Churn Risk Overview

KPI cards, risk distribution by tier, risk heatmap (plan type × contract type), churn probability vs. engagement score, and geographic distribution.

![Churn Risk Overview](tableau/screenshots/churn-risk-overview.png)

### Dashboard 2: High-Risk Customer Deep Dive

![High Risk Customers](tableau/screenshots/churn-risk-high.png)

### Dashboard 3: Model Performance & Insights

Feature importance rankings and churn probability analysis across customer segments.

![Model Performance & Insights](tableau/screenshots/model-performance-and-insights.png)

## Author

Built as a portfolio project demonstrating end-to-end data science and data engineering skills.

**MS in Data Science** — Indiana University Bloomington