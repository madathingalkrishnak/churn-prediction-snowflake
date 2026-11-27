-- ============================================================
-- Section 2: Synthetic Data Generation
-- Snowpark Python stored procedure that generates correlated
-- customer, transaction, event, ticket, and product data
-- ============================================================

USE WAREHOUSE ML_WH;
USE SCHEMA CHURN_ANALYTICS.RAW;

CREATE OR REPLACE PROCEDURE RAW.generate_synthetic_data(num_customers INT)
RETURNS VARCHAR
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
PACKAGES = ('snowflake-snowpark-python', 'pandas', 'numpy')
HANDLER = 'generate_data'
AS
$$
import pandas as pd
import numpy as np
from datetime import datetime, timedelta
import json

def save_to_table(session, df, table_name, overwrite=True):
    """Write a pandas DataFrame to a Snowflake table using SQL INSERT.
    Bypasses all pandas/pyarrow/Snowpark DataFrame issues by going straight to SQL."""

    if overwrite:
        session.sql(f"TRUNCATE TABLE IF EXISTS {table_name}").collect()

    cols = list(df.columns)
    col_str = ", ".join(cols)

    batch_size = 2000
    for start in range(0, len(df), batch_size):
        batch = df.iloc[start:start + batch_size]
        values_list = []
        for _, row in batch.iterrows():
            vals = []
            for col in cols:
                val = row[col]
                if val is None or val is pd.NaT or (isinstance(val, float) and np.isnan(val)):
                    vals.append("NULL")
                elif isinstance(val, (bool, np.bool_)):
                    vals.append("TRUE" if val else "FALSE")
                elif isinstance(val, (int, np.integer)):
                    vals.append(str(int(val)))
                elif isinstance(val, (float, np.floating)):
                    vals.append(str(round(float(val), 2)))
                else:
                    vals.append("'" + str(val).replace("'", "''") + "'")
            values_list.append("(" + ", ".join(vals) + ")")

        values_str = ",\n".join(values_list)
        sql = f"INSERT INTO {table_name} ({col_str}) SELECT * FROM VALUES {values_str}"
        session.sql(sql).collect()

def generate_data(session, num_customers):
    np.random.seed(42)

    # ---- Customer demographics ----
    customer_ids = [f'CUST-{str(i).zfill(6)}' for i in range(1, num_customers + 1)]

    base_date = datetime(2022, 1, 1)
    signup_dates = [base_date + timedelta(days=int(np.random.exponential(365)))
                    for _ in range(num_customers)]
    signup_dates = [min(d, datetime(2024, 12, 31)) for d in signup_dates]

    channels = np.random.choice(
        ['Organic Search', 'Paid Search', 'Social Media', 'Referral', 'Direct', 'Email Campaign'],
        size=num_customers,
        p=[0.25, 0.20, 0.15, 0.15, 0.15, 0.10]
    )

    plan_types = np.random.choice(
        ['Free', 'Basic', 'Pro', 'Enterprise'],
        size=num_customers,
        p=[0.30, 0.35, 0.25, 0.10]
    )

    charge_map = {'Free': 0, 'Basic': 29.99, 'Pro': 79.99, 'Enterprise': 199.99}
    monthly_charges = [charge_map[p] + np.random.normal(0, 5) for p in plan_types]
    monthly_charges = [max(0, c) for c in monthly_charges]

    contract_lengths = np.random.choice([1, 6, 12, 24], size=num_customers, p=[0.4, 0.25, 0.25, 0.1])

    ages = np.random.normal(38, 12, num_customers).astype(int)
    ages = np.clip(ages, 18, 80)

    genders = np.random.choice(['Male', 'Female', 'Non-binary', 'Prefer not to say'],
                                size=num_customers, p=[0.45, 0.45, 0.05, 0.05])

    income_brackets = np.random.choice(
        ['< $30K', '$30K-$60K', '$60K-$100K', '$100K-$150K', '> $150K'],
        size=num_customers, p=[0.15, 0.30, 0.30, 0.15, 0.10]
    )

    # ---- Churn labels with realistic correlations ----
    churn_probs = []
    for i in range(num_customers):
        base_prob = 0.20
        if plan_types[i] == 'Free': base_prob += 0.15
        elif plan_types[i] == 'Enterprise': base_prob -= 0.10
        if contract_lengths[i] == 1: base_prob += 0.10
        elif contract_lengths[i] >= 12: base_prob -= 0.08
        if channels[i] == 'Paid Search': base_prob += 0.05
        elif channels[i] == 'Referral': base_prob -= 0.07
        churn_probs.append(np.clip(base_prob, 0.05, 0.60))

    is_churned = np.random.binomial(1, churn_probs).astype(bool)

    churn_reasons_map = {
        'Free': ['Found alternative', 'No longer needed', 'Never fully adopted'],
        'Basic': ['Price too high', 'Missing features', 'Poor support', 'Switched to competitor'],
        'Pro': ['Budget cuts', 'Switched to competitor', 'Missing integrations', 'Poor support'],
        'Enterprise': ['Contract not renewed', 'Merger/acquisition', 'Budget reallocation']
    }

    churn_dates = []
    churn_reasons = []
    for i in range(num_customers):
        if is_churned[i]:
            days_to_churn = int(np.random.exponential(180)) + 30
            cd = signup_dates[i] + timedelta(days=days_to_churn)
            cd = min(cd, datetime(2024, 12, 31))
            churn_dates.append(cd.strftime('%Y-%m-%d'))
            churn_reasons.append(np.random.choice(churn_reasons_map[plan_types[i]]))
        else:
            churn_dates.append(None)
            churn_reasons.append(None)

    city_to_state = {
        'New York': 'NY', 'San Francisco': 'CA', 'Chicago': 'IL',
        'Austin': 'TX', 'Seattle': 'WA', 'Boston': 'MA',
        'Denver': 'CO', 'Portland': 'OR', 'Miami': 'FL', 'Atlanta': 'GA'
    }
    cities = np.random.choice(list(city_to_state.keys()), num_customers)
    states = [city_to_state[c] for c in cities]

    customers_df = pd.DataFrame({
        'CUSTOMER_ID': customer_ids,
        'SIGNUP_DATE': [d.strftime('%Y-%m-%d') for d in signup_dates],
        'CUSTOMER_NAME': [f'Customer {i}' for i in range(1, num_customers + 1)],
        'EMAIL': [f'customer{i}@example.com' for i in range(1, num_customers + 1)],
        'PHONE': [f'+1-555-{str(np.random.randint(1000000,9999999))}' for _ in range(num_customers)],
        'CITY': cities,
        'STATE': states,
        'COUNTRY': ['US'] * num_customers,
        'AGE': ages,
        'GENDER': genders,
        'INCOME_BRACKET': income_brackets,
        'ACQUISITION_CHANNEL': channels,
        'PLAN_TYPE': plan_types,
        'MONTHLY_CHARGE': monthly_charges,
        'CONTRACT_LENGTH': contract_lengths,
        'PAYMENT_METHOD': np.random.choice(['Credit Card', 'Debit Card', 'Bank Transfer', 'PayPal'],
                                            num_customers, p=[0.40, 0.25, 0.20, 0.15]),
        'IS_CHURNED': is_churned,
        'CHURN_DATE': churn_dates,
        'CHURN_REASON': churn_reasons
    })
    save_to_table(session, customers_df, 'RAW_CUSTOMERS', overwrite=True)

    # ---- Generate transactions ----
    transactions = []
    for i in range(num_customers):
        cid = customer_ids[i]
        start = signup_dates[i]
        end_date = datetime.strptime(churn_dates[i], '%Y-%m-%d') if churn_dates[i] else datetime(2024, 12, 31)

        if is_churned[i]:
            n_txns = max(1, int(np.random.exponential(5)))
        else:
            n_txns = max(3, int(np.random.exponential(15)))

        for t in range(n_txns):
            txn_date = start + timedelta(days=int(np.random.uniform(0, (end_date - start).days + 1)))
            txn_type = np.random.choice(
                ['purchase', 'renewal', 'upgrade', 'downgrade', 'refund'],
                p=[0.50, 0.25, 0.10, 0.08, 0.07]
            )
            amount = round(float(np.random.lognormal(3, 1)), 2)
            if txn_type == 'refund':
                amount = -abs(amount)

            transactions.append({
                'TRANSACTION_ID': f'TXN-{len(transactions)+1:08d}',
                'CUSTOMER_ID': cid,
                'TRANSACTION_DATE': txn_date.strftime('%Y-%m-%d %H:%M:%S'),
                'TRANSACTION_TYPE': txn_type,
                'PRODUCT_ID': f'PROD-{np.random.randint(1, 51):04d}',
                'PRODUCT_CATEGORY': np.random.choice(['Software', 'Add-on', 'Service', 'Hardware', 'Training']),
                'AMOUNT': amount,
                'QUANTITY': int(np.random.randint(1, 5)),
                'DISCOUNT_APPLIED': round(float(np.random.choice([0, 0, 0, 5, 10, 15, 20])), 2),
                'PAYMENT_METHOD': np.random.choice(['Credit Card', 'Debit Card', 'Bank Transfer', 'PayPal']),
                'STATUS': np.random.choice(['completed', 'completed', 'completed', 'pending', 'failed'],
                                            p=[0.85, 0.05, 0.05, 0.03, 0.02])
            })

    txn_df = pd.DataFrame(transactions)
    save_to_table(session, txn_df, 'RAW_TRANSACTIONS', overwrite=True)

    # ---- Generate customer events ----
    events = []
    for i in range(num_customers):
        cid = customer_ids[i]
        start = signup_dates[i]
        end_date = datetime.strptime(churn_dates[i], '%Y-%m-%d') if churn_dates[i] else datetime(2024, 12, 31)

        if is_churned[i]:
            n_events = max(5, int(np.random.exponential(20)))
        else:
            n_events = max(10, int(np.random.exponential(80)))

        for e in range(n_events):
            evt_date = start + timedelta(days=int(np.random.uniform(0, (end_date - start).days + 1)),
                                          hours=int(np.random.uniform(6, 23)),
                                          minutes=int(np.random.uniform(0, 60)))

            evt_type = np.random.choice(
                ['login', 'feature_use', 'page_view', 'support_ticket', 'complaint', 'feedback'],
                p=[0.30, 0.25, 0.25, 0.10, 0.05, 0.05]
            )

            category_map = {
                'login': 'engagement', 'feature_use': 'product',
                'page_view': 'engagement', 'support_ticket': 'support',
                'complaint': 'support', 'feedback': 'product'
            }

            events.append({
                'EVENT_ID': f'EVT-{len(events)+1:010d}',
                'CUSTOMER_ID': cid,
                'EVENT_TIMESTAMP': evt_date.strftime('%Y-%m-%d %H:%M:%S'),
                'EVENT_TYPE': evt_type,
                'EVENT_CATEGORY': category_map[evt_type],
                'EVENT_DETAIL': '{}',
                'DEVICE_TYPE': np.random.choice(['Desktop', 'Mobile', 'Tablet'], p=[0.50, 0.35, 0.15]),
                'SESSION_ID': f'SES-{np.random.randint(100000, 999999)}'
            })

    evt_df = pd.DataFrame(events)
    batch_size = 100000
    for start_idx in range(0, len(evt_df), batch_size):
        batch = evt_df.iloc[start_idx:start_idx + batch_size]
        overwrite = (start_idx == 0)
        save_to_table(session, batch, 'RAW_CUSTOMER_EVENTS', overwrite=overwrite)

    # ---- Generate support tickets ----
    tickets = []
    for i in range(num_customers):
        cid = customer_ids[i]
        start = signup_dates[i]
        end_date = datetime.strptime(churn_dates[i], '%Y-%m-%d') if churn_dates[i] else datetime(2024, 12, 31)

        if is_churned[i]:
            n_tickets = max(0, int(np.random.poisson(3)))
        else:
            n_tickets = max(0, int(np.random.poisson(1.5)))

        for _ in range(n_tickets):
            created = start + timedelta(days=int(np.random.uniform(0, (end_date - start).days + 1)))
            resolution_hrs = max(0.5, float(np.random.lognormal(2, 1)))
            resolved = created + timedelta(hours=resolution_hrs)

            if resolution_hrs < 4:
                csat = np.random.choice([4, 5], p=[0.3, 0.7])
            elif resolution_hrs < 24:
                csat = np.random.choice([3, 4, 5], p=[0.3, 0.5, 0.2])
            else:
                csat = np.random.choice([1, 2, 3], p=[0.3, 0.4, 0.3])

            tickets.append({
                'TICKET_ID': f'TKT-{len(tickets)+1:07d}',
                'CUSTOMER_ID': cid,
                'CREATED_DATE': created.strftime('%Y-%m-%d %H:%M:%S'),
                'RESOLVED_DATE': resolved.strftime('%Y-%m-%d %H:%M:%S'),
                'CATEGORY': np.random.choice(['billing', 'technical', 'feature_request', 'complaint'],
                                              p=[0.25, 0.35, 0.20, 0.20]),
                'PRIORITY': np.random.choice(['low', 'medium', 'high', 'critical'],
                                              p=[0.30, 0.40, 0.20, 0.10]),
                'SATISFACTION_SCORE': int(csat),
                'RESOLUTION_TIME_HRS': round(resolution_hrs, 2),
                'AGENT_ID': f'AGENT-{np.random.randint(1, 21):03d}'
            })

    tkt_df = pd.DataFrame(tickets)
    save_to_table(session, tkt_df, 'RAW_SUPPORT_TICKETS', overwrite=True)

    # ---- Generate products ----
    products = []
    categories = ['Software', 'Add-on', 'Service', 'Hardware', 'Training']
    for pid in range(1, 51):
        cat = categories[(pid - 1) % len(categories)]
        products.append({
            'PRODUCT_ID': f'PROD-{pid:04d}',
            'PRODUCT_NAME': f'{cat} Product {pid}',
            'PRODUCT_CATEGORY': cat,
            'PRODUCT_TYPE': np.random.choice(['subscription', 'one-time', 'usage-based']),
            'BASE_PRICE': round(float(np.random.lognormal(3.5, 0.8)), 2),
            'LAUNCH_DATE': (datetime(2020, 1, 1) + timedelta(days=int(np.random.uniform(0, 1500)))).strftime('%Y-%m-%d'),
            'IS_ACTIVE': bool(np.random.choice([True, True, True, False]))
        })

    prod_df = pd.DataFrame(products)
    save_to_table(session, prod_df, 'RAW_PRODUCTS', overwrite=True)

    return f'Generated {num_customers} customers, {len(transactions)} transactions, {len(events)} events, {len(tickets)} tickets, 50 products'
$$;

-- Execute the data generation (5000 customers)
CALL RAW.generate_synthetic_data(5000);
