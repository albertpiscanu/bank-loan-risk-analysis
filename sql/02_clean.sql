-- =====================================================================
-- 02_clean.sql
-- Bank Customer & Loan Risk Analysis (Berka / PKDD'99 dataset)
--
-- Step 2: build a "clean" schema from the raw tables:
--   * convert text to proper types (dates, numbers)
--   * translate Czech codes to English
--   * decode the client birth number into birth date and gender
--   * turn "?" and empty strings into NULL
--   * add primary keys, foreign keys and indexes
--
-- The raw tables stay untouched, so this script can be re-run anytime.
-- Run it in pgAdmin's Query Tool on the "bank" database (F5).
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS clean;

DROP TABLE IF EXISTS clean.trans, clean.orders, clean.loan, clean.card,
                     clean.disp, clean.client, clean.account, clean.district
                     CASCADE;

-- ---------------------------------------------------------------------
-- district: demographic data for the 77 districts
-- A12 and A15 contain "?" for missing values -> NULL
-- ---------------------------------------------------------------------
CREATE TABLE clean.district AS
SELECT
    a1::INT                         AS district_id,
    a2                              AS district_name,
    a3                              AS region,
    a4::INT                         AS inhabitants,
    a9::INT                         AS num_cities,
    a10::NUMERIC                    AS urban_ratio_pct,
    a11::INT                        AS avg_salary,
    NULLIF(a12, '?')::NUMERIC       AS unemployment_1995_pct,
    a13::NUMERIC                    AS unemployment_1996_pct,
    a14::INT                        AS entrepreneurs_per_1000,
    NULLIF(a15, '?')::INT           AS crimes_1995,
    a16::INT                        AS crimes_1996
FROM raw.district;

-- ---------------------------------------------------------------------
-- account
-- ---------------------------------------------------------------------
CREATE TABLE clean.account AS
SELECT
    account_id::INT                         AS account_id,
    district_id::INT                        AS district_id,
    CASE frequency
        WHEN 'POPLATEK MESICNE'   THEN 'monthly'
        WHEN 'POPLATEK TYDNE'     THEN 'weekly'
        WHEN 'POPLATEK PO OBRATU' THEN 'after transaction'
        ELSE frequency
    END                                     AS statement_frequency,
    TO_DATE('19' || date, 'YYYYMMDD')       AS open_date
FROM raw.account;

-- ---------------------------------------------------------------------
-- client
-- birth_number is YYMMDD for men and YY(MM+50)DD for women
-- ---------------------------------------------------------------------
CREATE TABLE clean.client AS
SELECT
    client_id::INT                                          AS client_id,
    district_id::INT                                        AS district_id,
    CASE WHEN SUBSTRING(birth_number, 3, 2)::INT > 50
         THEN 'F' ELSE 'M' END                              AS gender,
    MAKE_DATE(
        1900 + SUBSTRING(birth_number, 1, 2)::INT,
        SUBSTRING(birth_number, 3, 2)::INT
            - CASE WHEN SUBSTRING(birth_number, 3, 2)::INT > 50 THEN 50 ELSE 0 END,
        SUBSTRING(birth_number, 5, 2)::INT
    )                                                       AS birth_date
FROM raw.client;

-- ---------------------------------------------------------------------
-- disp: links clients to accounts (OWNER or DISPONENT = authorised user)
-- ---------------------------------------------------------------------
CREATE TABLE clean.disp AS
SELECT
    disp_id::INT     AS disp_id,
    client_id::INT   AS client_id,
    account_id::INT  AS account_id,
    LOWER(type)      AS disp_type
FROM raw.disp;

-- ---------------------------------------------------------------------
-- card: issued has the form "YYMMDD hh:mm:ss" -> keep the date part
-- ---------------------------------------------------------------------
CREATE TABLE clean.card AS
SELECT
    card_id::INT                                        AS card_id,
    disp_id::INT                                        AS disp_id,
    type                                                AS card_type,
    TO_DATE('19' || LEFT(issued, 6), 'YYYYMMDD')        AS issue_date
FROM raw.card;

-- ---------------------------------------------------------------------
-- loan
-- status: A = finished, paid       B = finished, NOT paid (default)
--         C = running, OK so far   D = running, client in debt
-- ---------------------------------------------------------------------
CREATE TABLE clean.loan AS
SELECT
    loan_id::INT                            AS loan_id,
    account_id::INT                         AS account_id,
    TO_DATE('19' || date, 'YYYYMMDD')       AS loan_date,
    amount::NUMERIC                         AS amount,
    duration::INT                           AS duration_months,
    payments::NUMERIC                       AS monthly_payment,
    status                                  AS status_code,
    CASE status
        WHEN 'A' THEN 'finished - paid'
        WHEN 'B' THEN 'finished - not paid'
        WHEN 'C' THEN 'running - OK'
        WHEN 'D' THEN 'running - in debt'
    END                                     AS status,
    status IN ('B', 'D')                    AS is_bad_loan
FROM raw.loan;

-- ---------------------------------------------------------------------
-- orders: permanent payment orders
-- ---------------------------------------------------------------------
CREATE TABLE clean.orders AS
SELECT
    order_id::INT                           AS order_id,
    account_id::INT                         AS account_id,
    bank_to,
    account_to,
    amount::NUMERIC                         AS amount,
    CASE TRIM(k_symbol)
        WHEN 'POJISTNE' THEN 'insurance'
        WHEN 'SIPO'     THEN 'household'
        WHEN 'LEASING'  THEN 'leasing'
        WHEN 'UVER'     THEN 'loan payment'
        WHEN ''         THEN NULL
        ELSE k_symbol
    END                                     AS purpose
FROM raw.orders;

-- ---------------------------------------------------------------------
-- trans: ~1 million transactions (this one takes a few seconds)
-- ---------------------------------------------------------------------
CREATE TABLE clean.trans AS
SELECT
    trans_id::INT                           AS trans_id,
    account_id::INT                         AS account_id,
    TO_DATE('19' || date, 'YYYYMMDD')       AS trans_date,
    CASE type
        WHEN 'PRIJEM' THEN 'credit'
        WHEN 'VYDAJ'  THEN 'withdrawal'
        WHEN 'VYBER'  THEN 'withdrawal'     -- a few rows use this code
        ELSE type
    END                                     AS trans_type,
    CASE operation
        WHEN 'VKLAD'          THEN 'cash deposit'
        WHEN 'PREVOD Z UCTU'  THEN 'transfer from other bank'
        WHEN 'VYBER'          THEN 'cash withdrawal'
        WHEN 'VYBER KARTOU'   THEN 'card withdrawal'
        WHEN 'PREVOD NA UCET' THEN 'transfer to other bank'
        WHEN ''               THEN NULL
        ELSE operation
    END                                     AS operation,
    amount::NUMERIC                         AS amount,
    balance::NUMERIC                        AS balance,
    CASE TRIM(k_symbol)
        WHEN 'POJISTNE'    THEN 'insurance'
        WHEN 'SLUZBY'      THEN 'statement fee'
        WHEN 'UROK'        THEN 'interest credited'
        WHEN 'SANKC. UROK' THEN 'penalty interest'
        WHEN 'SIPO'        THEN 'household'
        WHEN 'DUCHOD'      THEN 'pension'
        WHEN 'UVER'        THEN 'loan payment'
        WHEN ''            THEN NULL
        ELSE k_symbol
    END                                     AS purpose,
    NULLIF(bank, '')                        AS partner_bank,
    NULLIF(account, '')                     AS partner_account
FROM raw.trans;

-- ---------------------------------------------------------------------
-- Keys and indexes: make the relationships explicit and joins fast
-- ---------------------------------------------------------------------
ALTER TABLE clean.district ADD PRIMARY KEY (district_id);
ALTER TABLE clean.account  ADD PRIMARY KEY (account_id);
ALTER TABLE clean.client   ADD PRIMARY KEY (client_id);
ALTER TABLE clean.disp     ADD PRIMARY KEY (disp_id);
ALTER TABLE clean.card     ADD PRIMARY KEY (card_id);
ALTER TABLE clean.loan     ADD PRIMARY KEY (loan_id);
ALTER TABLE clean.orders   ADD PRIMARY KEY (order_id);
ALTER TABLE clean.trans    ADD PRIMARY KEY (trans_id);

ALTER TABLE clean.account ADD FOREIGN KEY (district_id) REFERENCES clean.district;
ALTER TABLE clean.client  ADD FOREIGN KEY (district_id) REFERENCES clean.district;
ALTER TABLE clean.disp    ADD FOREIGN KEY (client_id)   REFERENCES clean.client;
ALTER TABLE clean.disp    ADD FOREIGN KEY (account_id)  REFERENCES clean.account;
ALTER TABLE clean.card    ADD FOREIGN KEY (disp_id)     REFERENCES clean.disp;
ALTER TABLE clean.loan    ADD FOREIGN KEY (account_id)  REFERENCES clean.account;
ALTER TABLE clean.orders  ADD FOREIGN KEY (account_id)  REFERENCES clean.account;
ALTER TABLE clean.trans   ADD FOREIGN KEY (account_id)  REFERENCES clean.account;

CREATE INDEX ON clean.trans (account_id, trans_date);

-- ---------------------------------------------------------------------
-- Check: any code we did not translate shows up here.
-- Ideally every row below is in English or NULL.
-- ---------------------------------------------------------------------
SELECT 'trans_type' AS column_name, trans_type AS value, COUNT(*) FROM clean.trans GROUP BY trans_type
UNION ALL
SELECT 'operation', operation, COUNT(*) FROM clean.trans GROUP BY operation
UNION ALL
SELECT 'trans purpose', purpose, COUNT(*) FROM clean.trans GROUP BY purpose
UNION ALL
SELECT 'order purpose', purpose, COUNT(*) FROM clean.orders GROUP BY purpose
UNION ALL
SELECT 'frequency', statement_frequency, COUNT(*) FROM clean.account GROUP BY statement_frequency
UNION ALL
SELECT 'loan status', status, COUNT(*) FROM clean.loan GROUP BY status
ORDER BY 1, 3 DESC;
