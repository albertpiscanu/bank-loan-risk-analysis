-- =====================================================================
-- 04_report_views.sql
-- Bank Customer & Loan Risk Analysis (Berka / PKDD'99 dataset)
--
-- Step 4: report views for Power BI.
-- Heavy work (1M transactions) stays in PostgreSQL; Power BI loads only
-- these small, dashboard-ready views from the "report" schema.
-- Run in pgAdmin's Query Tool on the "bank" database (F5).
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS report;

-- ---------------------------------------------------------------------
-- 1. loan_analysis: one row per loan, with everything the risk page needs
--    (amount band, duration, region, borrower, balance BEFORE the loan)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW report.loan_analysis AS
WITH balance_before_loan AS (
    SELECT
        l.loan_id,
        AVG(t.balance) AS avg_balance_before
    FROM clean.loan l
    JOIN clean.trans t ON t.account_id = l.account_id
    WHERE t.trans_date < l.loan_date
    GROUP BY l.loan_id
),
owner AS (
    SELECT d.account_id, c.gender, c.birth_date
    FROM clean.disp d
    JOIN clean.client c ON c.client_id = d.client_id
    WHERE d.disp_type = 'owner'
)
SELECT
    l.loan_id,
    l.account_id,
    l.loan_date,
    EXTRACT(YEAR FROM l.loan_date)::INT                 AS loan_year,
    l.amount,
    CASE
        WHEN l.amount < 50000  THEN '1. under 50k'
        WHEN l.amount < 100000 THEN '2. 50k-100k'
        WHEN l.amount < 200000 THEN '3. 100k-200k'
        ELSE '4. 200k+'
    END                                                 AS amount_band,
    l.duration_months,
    l.monthly_payment,
    l.status,
    l.is_bad_loan,
    CASE WHEN l.is_bad_loan THEN 1 ELSE 0 END           AS bad_loan_flag,
    dist.district_name,
    dist.region,
    o.gender,
    DATE_PART('year', AGE(l.loan_date, o.birth_date))::INT AS age_at_loan,
    ROUND(b.avg_balance_before, 0)                      AS avg_balance_before,
    CASE
        WHEN b.avg_balance_before IS NULL  THEN '0. no history'
        WHEN b.avg_balance_before < 20000 THEN '1. under 20k'
        WHEN b.avg_balance_before < 40000 THEN '2. 20k-40k'
        WHEN b.avg_balance_before < 60000 THEN '3. 40k-60k'
        ELSE '4. 60k+'
    END                                                 AS balance_band
FROM clean.loan l
JOIN clean.account a         ON a.account_id = l.account_id
JOIN clean.district dist     ON dist.district_id = a.district_id
LEFT JOIN owner o            ON o.account_id = l.account_id
LEFT JOIN balance_before_loan b ON b.loan_id = l.loan_id;

-- ---------------------------------------------------------------------
-- 2. monthly_activity: one row per month (overview page line charts)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW report.monthly_activity AS
SELECT
    DATE_TRUNC('month', trans_date)::DATE                   AS month,
    COUNT(*)                                                AS num_transactions,
    ROUND(SUM(amount), 0)                                   AS total_amount,
    COUNT(DISTINCT account_id)                              AS active_accounts,
    ROUND(1.0 * COUNT(*) / COUNT(DISTINCT account_id), 1)   AS transactions_per_account
FROM clean.trans
GROUP BY 1;

-- ---------------------------------------------------------------------
-- 3. operation_mix: what customers use their accounts for
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW report.operation_mix AS
SELECT
    COALESCE(operation, 'interest credited')    AS operation,
    COUNT(*)                                    AS num_transactions,
    ROUND(AVG(amount), 0)                       AS avg_amount,
    ROUND(SUM(amount), 0)                       AS total_amount
FROM clean.trans
GROUP BY 1;

-- ---------------------------------------------------------------------
-- 4. account_profile: one row per account (customers & opportunities page)
--    1998 balance, card, loan status and the recommended offer
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW report.account_profile AS
WITH balance_1998 AS (
    SELECT account_id, AVG(balance) AS avg_balance_1998
    FROM clean.trans
    WHERE trans_date >= DATE '1998-01-01'
    GROUP BY account_id
),
card_accounts AS (
    SELECT DISTINCT d.account_id
    FROM clean.disp d
    JOIN clean.card c ON c.disp_id = d.disp_id
),
loan_info AS (
    SELECT account_id, BOOL_OR(is_bad_loan) AS has_bad_loan
    FROM clean.loan
    GROUP BY account_id
),
owner AS (
    SELECT d.account_id, c.gender, c.birth_date
    FROM clean.disp d
    JOIN clean.client c ON c.client_id = d.client_id
    WHERE d.disp_type = 'owner'
)
SELECT
    a.account_id,
    a.open_date,
    a.statement_frequency,
    dist.district_name,
    dist.region,
    o.gender,
    DATE_PART('year', AGE(DATE '1999-01-01', o.birth_date))::INT AS age_end_1998,
    ROUND(b.avg_balance_1998, 0)                            AS avg_balance_1998,
    CASE
        WHEN b.avg_balance_1998 IS NULL   THEN '0. no 1998 activity'
        WHEN b.avg_balance_1998 < 20000   THEN '1. under 20k'
        WHEN b.avg_balance_1998 < 40000   THEN '2. 20k-40k'
        WHEN b.avg_balance_1998 < 60000   THEN '3. 40k-60k'
        ELSE '4. 60k+'
    END                                                     AS balance_band_1998,
    (ca.account_id IS NOT NULL)                             AS has_card,
    (li.account_id IS NOT NULL)                             AS has_loan,
    COALESCE(li.has_bad_loan, FALSE)                        AS has_bad_loan,
    CASE
        WHEN ca.account_id IS NOT NULL          THEN 'already has card'
        WHEN COALESCE(li.has_bad_loan, FALSE)   THEN 'excluded: bad loan'
        WHEN b.avg_balance_1998 >= 60000        THEN 'offer gold card'
        WHEN b.avg_balance_1998 >= 40000        THEN 'offer standard card'
        ELSE 'no offer'
    END                                                     AS card_offer
FROM clean.account a
JOIN clean.district dist   ON dist.district_id = a.district_id
LEFT JOIN owner o          ON o.account_id = a.account_id
LEFT JOIN balance_1998 b   ON b.account_id = a.account_id
LEFT JOIN card_accounts ca ON ca.account_id = a.account_id
LEFT JOIN loan_info li     ON li.account_id = a.account_id;

-- ---------------------------------------------------------------------
-- Check: row counts (expected: 682 loans, about 70 months, 6 operations,
-- 4500 accounts)
-- ---------------------------------------------------------------------
SELECT 'loan_analysis' AS view_name, COUNT(*) AS row_count FROM report.loan_analysis
UNION ALL SELECT 'monthly_activity', COUNT(*) FROM report.monthly_activity
UNION ALL SELECT 'operation_mix',    COUNT(*) FROM report.operation_mix
UNION ALL SELECT 'account_profile',  COUNT(*) FROM report.account_profile;
