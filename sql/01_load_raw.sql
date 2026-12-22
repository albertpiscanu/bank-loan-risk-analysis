-- =====================================================================
-- 01_load_raw.sql
-- Bank Customer & Loan Risk Analysis (Berka / PKDD'99 dataset)
--
-- Step 1: load the 8 raw CSV files into a "raw" schema, untouched.
-- Every column is stored as TEXT on purpose: the raw data has odd
-- formats (dates like 930705, "?" for missing values, Czech words),
-- so we load it exactly as it is and clean it in the next script.
--
-- How to run: open pgAdmin -> database "bank" -> Query Tool,
-- paste this whole file and press F5 (Execute script).
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS raw;

-- Drop old copies so the script can be re-run safely
DROP TABLE IF EXISTS raw.account, raw.card, raw.client, raw.disp,
                     raw.district, raw.loan, raw.orders, raw.trans;

-- ---------- Create raw tables (all TEXT) ----------

CREATE TABLE raw.account (
    account_id   TEXT,
    district_id  TEXT,
    frequency    TEXT,   -- statement frequency, in Czech
    date         TEXT    -- YYMMDD
);

CREATE TABLE raw.card (
    card_id  TEXT,
    disp_id  TEXT,
    type     TEXT,       -- junior / classic / gold
    issued   TEXT        -- YYMMDD hh:mm:ss
);

CREATE TABLE raw.client (
    client_id     TEXT,
    birth_number  TEXT,  -- YYMMDD for men, YY(MM+50)DD for women
    district_id   TEXT
);

CREATE TABLE raw.disp (
    disp_id     TEXT,
    client_id   TEXT,
    account_id  TEXT,
    type        TEXT     -- OWNER / DISPONENT
);

CREATE TABLE raw.district (
    a1  TEXT,  -- district_id
    a2  TEXT,  -- district name
    a3  TEXT,  -- region
    a4  TEXT,  -- number of inhabitants
    a5  TEXT,  -- municipalities with < 499 inhabitants
    a6  TEXT,  -- municipalities with 500-1999 inhabitants
    a7  TEXT,  -- municipalities with 2000-9999 inhabitants
    a8  TEXT,  -- municipalities with > 10000 inhabitants
    a9  TEXT,  -- number of cities
    a10 TEXT,  -- ratio of urban inhabitants (%)
    a11 TEXT,  -- average salary
    a12 TEXT,  -- unemployment rate 1995 (%)
    a13 TEXT,  -- unemployment rate 1996 (%)
    a14 TEXT,  -- entrepreneurs per 1000 inhabitants
    a15 TEXT,  -- crimes committed in 1995
    a16 TEXT   -- crimes committed in 1996
);

CREATE TABLE raw.loan (
    loan_id     TEXT,
    account_id  TEXT,
    date        TEXT,    -- YYMMDD
    amount      TEXT,
    duration    TEXT,    -- months
    payments    TEXT,    -- monthly payment
    status      TEXT     -- A, B, C, D (explained in the cleaning script)
);

-- "order" is a reserved word in SQL, so this table is called "orders"
CREATE TABLE raw.orders (
    order_id    TEXT,
    account_id  TEXT,
    bank_to     TEXT,
    account_to  TEXT,
    amount      TEXT,
    k_symbol    TEXT     -- payment purpose, in Czech
);

CREATE TABLE raw.trans (
    trans_id    TEXT,
    account_id  TEXT,
    date        TEXT,    -- YYMMDD
    type        TEXT,    -- PRIJEM = credit, VYDAJ = withdrawal
    operation   TEXT,    -- in Czech
    amount      TEXT,
    balance     TEXT,
    k_symbol    TEXT,    -- in Czech
    bank        TEXT,
    account     TEXT
);

-- ---------- Load the CSV files ----------
-- Files use ";" as separator and have a header row.
-- If your folder is different, change the path in each line.

COPY raw.account  FROM 'C:\bank project\data\account.csv'  WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.card     FROM 'C:\bank project\data\card.csv'     WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.client   FROM 'C:\bank project\data\client.csv'   WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.disp     FROM 'C:\bank project\data\disp.csv'     WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.district FROM 'C:\bank project\data\district.csv' WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.loan     FROM 'C:\bank project\data\loan.csv'     WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.orders   FROM 'C:\bank project\data\order.csv'    WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');
COPY raw.trans    FROM 'C:\bank project\data\trans.csv'    WITH (FORMAT csv, DELIMITER ';', HEADER true, ENCODING 'LATIN1');

-- ---------- Check: row counts ----------
-- Expected: account 4500, card 892, client 5369, disp 5369,
--           district 77, loan 682, orders 6471, trans 1056320

SELECT 'account'  AS table_name, COUNT(*) AS row_count FROM raw.account
UNION ALL SELECT 'card',     COUNT(*) FROM raw.card
UNION ALL SELECT 'client',   COUNT(*) FROM raw.client
UNION ALL SELECT 'disp',     COUNT(*) FROM raw.disp
UNION ALL SELECT 'district', COUNT(*) FROM raw.district
UNION ALL SELECT 'loan',     COUNT(*) FROM raw.loan
UNION ALL SELECT 'orders',   COUNT(*) FROM raw.orders
UNION ALL SELECT 'trans',    COUNT(*) FROM raw.trans;
