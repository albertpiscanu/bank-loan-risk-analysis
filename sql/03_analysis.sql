-- =====================================================================
-- 03_analysis.sql
-- Bank Customer & Loan Risk Analysis (Berka / PKDD'99 dataset)
--
-- Analysis queries, grouped by the 5 business questions.
-- Each query has a comment with the question it answers and the finding.
-- Run one query at a time: highlight it in pgAdmin and press F5.
-- =====================================================================


-- =====================================================================
-- Q1. Who are the bank's customers?
-- =====================================================================

-- 1.1 Clients by gender, with share of total
-- Finding: [write what you see, e.g. "the split is roughly 50/50"]
SELECT
    gender,
    COUNT(*)                                            AS num_clients,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct
FROM clean.client
GROUP BY gender;


-- 1.2 Top 5 districts by number of accounts
-- Finding: [write what you see]
SELECT
    d.district_name,
    COUNT(*) AS num_accounts
FROM clean.account a
JOIN clean.district d ON a.district_id = d.district_id
GROUP BY d.district_name
ORDER BY num_accounts DESC
LIMIT 5;


-- =====================================================================
-- Q2. How healthy is the loan portfolio?
-- =====================================================================

-- 2.1 Overall bad-loan rate (bad = status B or D)
-- Finding: 76 of 682 loans are bad (11.1%), about 1 in 9.
SELECT
    COUNT(*)                                                          AS total_loans,
    COUNT(*) FILTER (WHERE is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM clean.loan;


-- =====================================================================
-- Q3. What separates good borrowers from bad ones?
-- =====================================================================

-- 3.1 Bad-loan rate by loan duration
-- Finding: 12-month loans have the lowest bad-loan rate (8.4% vs ~12% for
-- longer loans), but the difference is small and partly affected by longer
-- loans still running when the data ends.
SELECT
    duration_months,
    COUNT(*)                                                          AS num_loans,
    COUNT(*) FILTER (WHERE is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM clean.loan
GROUP BY duration_months
ORDER BY duration_months;


-- 3.2 Bad-loan rate by loan size
-- Finding: risk rises with loan size. Loans over 200k go bad 18.9% of the
-- time vs 4.0% for loans under 50k (almost 5x). The 200k+ band is 27% of
-- all loans (185 of 682) but 46% of all bad loans (35 of 76).
-- Result: under 50k 126 loans / 5 bad / 4.0% | 50k-100k 179 / 18 / 10.1%
--         100k-200k 192 / 18 / 9.4%          | 200k+ 185 / 35 / 18.9%
SELECT
    CASE
        WHEN amount < 50000  THEN '1. under 50k'
        WHEN amount < 100000 THEN '2. 50k-100k'
        WHEN amount < 200000 THEN '3. 100k-200k'
        ELSE '4. 200k+'
    END                                                               AS amount_band,
    COUNT(*)                                                          AS num_loans,
    COUNT(*) FILTER (WHERE is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM clean.loan
GROUP BY amount_band
ORDER BY amount_band;


-- 3.3 Bad-loan rate by region
-- Finding: west Bohemia has the highest bad-loan rate (15.8%, 4.7 points
-- above the 11.1% average) and north Bohemia the lowest (1.6%, just 1 bad
-- loan out of 61). Regions have only 57-129 loans each, so a few loans move
-- the percentages a lot. The most credible signal is north Moravia: 15.4% on
-- 117 loans. Overall, region is a weaker risk factor than loan size.
-- Result: west Bohemia 57/9/15.8% | north Moravia 117/18/15.4%
--         south Bohemia 60/9/15.0% | central Bohemia 90/10/11.1%
--         east Bohemia 84/9/10.7%  | south Moravia 129/13/10.1%
--         Prague 84/7/8.3%         | north Bohemia 61/1/1.6%
SELECT
    d.region,
    COUNT(*)                                                            AS num_loans,
    COUNT(*) FILTER (WHERE l.is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE l.is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM clean.loan l
JOIN clean.account a  ON l.account_id = a.account_id
JOIN clean.district d ON a.district_id = d.district_id
GROUP BY d.region
ORDER BY bad_loan_pct DESC;


-- 3.4 Average account balance BEFORE the loan, good vs bad loans
-- Only transactions before loan_date are used: the bank can only judge a
-- client on what it knew when it granted the loan (no look-ahead).
-- Finding: bad borrowers had a lower average balance before the loan
-- (37,529 vs 44,369, about 15% lower). A real but modest difference:
-- averages alone do not separate good and bad borrowers clearly.
-- Result: good 606 loans / avg 44,369 | bad 76 loans / avg 37,529
WITH balance_before_loan AS (
    SELECT
        l.loan_id,
        l.is_bad_loan,
        AVG(t.balance) AS avg_balance
    FROM clean.loan l
    JOIN clean.trans t ON t.account_id = l.account_id
    WHERE t.trans_date < l.loan_date
    GROUP BY l.loan_id, l.is_bad_loan
)
SELECT
    is_bad_loan,
    COUNT(*)                    AS num_loans,
    ROUND(AVG(avg_balance), 0)  AS avg_balance_before_loan
FROM balance_before_loan
GROUP BY is_bad_loan;


-- 3.5 Bad-loan rate by average balance BEFORE the loan (bands)
-- Finding: the lower the balance before the loan, the higher the risk, and
-- the pattern is steady across all bands: 53.8% under 20k, 13.9% at
-- 20k-40k, 9.3% at 40k-60k and 3.3% above 60k. Clients in the 20k-40k band
-- go bad about 4x as often as those above 60k. The under-20k band is tiny
-- (13 loans, 7 bad), but 54% against an 11.1% average is too extreme to be
-- chance alone: a red flag worth watching.
-- The simple average in 3.4 (15% lower balance) hid how strong this is.
-- Result: under 20k 13/7/53.8% | 20k-40k 266/37/13.9%
--         40k-60k 311/29/9.3%  | 60k+ 92/3/3.3%
WITH balance_before_loan AS (
    SELECT
        l.loan_id,
        l.is_bad_loan,
        AVG(t.balance) AS avg_balance
    FROM clean.loan l
    JOIN clean.trans t ON t.account_id = l.account_id
    WHERE t.trans_date < l.loan_date
    GROUP BY l.loan_id, l.is_bad_loan
)
SELECT
    CASE
        WHEN avg_balance < 20000 THEN '1. under 20k'
        WHEN avg_balance < 40000 THEN '2. 20k-40k'
        WHEN avg_balance < 60000 THEN '3. 40k-60k'
        ELSE '4. 60k+'
    END                                                               AS balance_band,
    COUNT(*)                                                          AS num_loans,
    COUNT(*) FILTER (WHERE is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM balance_before_loan
GROUP BY balance_band
ORDER BY balance_band;


-- 3.6 Risk matrix: bad-loan rate by loan size AND balance before the loan
-- Finding: the risk concentrates in large loans to low-balance clients.
-- 200k+ loans with a 20k-40k balance went bad 26.8% of the time (56 loans),
-- and 200k+ with under 20k 83.3% (only 6 loans). Together they form one
-- clear high-risk segment: loans of 200k+ to clients with under 40k balance.
-- 100k-200k with 20k-40k is also above average (16.9% on 71 loans).
-- Cells with fewer than ~10 loans are too small to trust on their own.
SELECT
    amount_band,
    balance_band,
    COUNT(*)                                                          AS num_loans,
    COUNT(*) FILTER (WHERE is_bad_loan)                               AS bad_loans,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_bad_loan) / COUNT(*), 1)  AS bad_loan_pct
FROM report.loan_analysis
GROUP BY amount_band, balance_band
ORDER BY amount_band, balance_band;


-- 3.7 Credit policy simulation: extra checks for high-risk loans
-- Rule A: loans of 200k+ to clients with an average balance under 40k
--         before the loan get extra checks (collateral, proof of income).
-- Rule B (wider): the same for loans of 100k+.
-- Finding: Rule A flags only 62 loans (9% of all loans) but catches 20 of
-- the 76 bad loans (26.3%), and 41.3% of the money in bad loans
-- (6.44M of 15.58M), because it targets the largest loans. 32% of flagged
-- loans are bad, almost 3x the 11.1% average.
-- Rule B flags 135 loans (20%) and catches 33 bad loans (43.4%), but the
-- extra 73 loans it adds contain only 13 bad ones (18%), barely above
-- average. Recommendation: Rule A. It is a check, not a rejection, so the
-- 42 good clients it flags are reviewed, not lost.
-- Result: Rule A 62 flagged / 20 bad / 42 good / 26.3% of bad loans,
--         41.3% of bad-loan money | Rule B 135 / 33 / 102 / 43.4%
WITH flagged AS (
    SELECT
        *,
        (amount >= 200000 AND avg_balance_before < 40000) AS flagged_by_rule  -- Rule A
        -- Rule B: change 200000 to 100000
    FROM report.loan_analysis
)
SELECT
    COUNT(*) FILTER (WHERE flagged_by_rule)                           AS loans_flagged,
    COUNT(*) FILTER (WHERE flagged_by_rule AND is_bad_loan)           AS bad_loans_caught,
    COUNT(*) FILTER (WHERE flagged_by_rule AND NOT is_bad_loan)       AS good_loans_flagged,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flagged_by_rule AND is_bad_loan)
          / COUNT(*) FILTER (WHERE is_bad_loan), 1)                   AS pct_bad_loans_caught,
    SUM(amount) FILTER (WHERE flagged_by_rule AND is_bad_loan)        AS bad_amount_caught,
    SUM(amount) FILTER (WHERE is_bad_loan)                            AS bad_amount_total,
    ROUND(100.0 * SUM(amount) FILTER (WHERE flagged_by_rule AND is_bad_loan)
          / SUM(amount) FILTER (WHERE is_bad_loan), 1)                AS pct_bad_amount_caught
FROM flagged;


-- =====================================================================
-- Q4. How do customers use their accounts?
-- =====================================================================

-- 4.1 Monthly transaction volume, 1993-1998
-- Finding: activity grew from 177 transactions (702k) in Jan 1993 to about
-- 23,500-25,700 per month (149-172 million) by late 1998, over 100x.
-- Most of this growth comes from the bank opening new accounts over the
-- years, not necessarily from each customer transacting more (see 4.2).
-- Result (first/last months): 1993-01 177 / 702,158 | 1993-02 395 / 2,726,925
--   1993-03 676 / 4,730,319 | 1998-10 25,689 / 151,889,624
--   1998-11 25,341 / 148,842,094 | 1998-12 23,553 / 171,697,094
SELECT
    DATE_TRUNC('month', trans_date)::DATE  AS month,
    COUNT(*)                               AS num_transactions,
    ROUND(SUM(amount), 0)                  AS total_amount
FROM clean.trans
GROUP BY month
ORDER BY month;


-- 4.2 Activity per active account, by month
-- Finding: the growth in 4.1 is mostly the bank growing. Active accounts
-- rose from 96 (Jan 1993) to about 4,480 (Dec 1997), roughly 47x, while
-- transactions per account rose only from 1.8 to about 5.5 and then stayed
-- flat from around 1997. Customers settled into a stable pattern of ~5-5.5
-- transactions a month. December stands out (6.3 in Dec 1997): a year-end
-- peak in activity.
-- Result (sample): 1993-01 177 tx / 96 accounts / 1.8 per account
--   1993-04 913 / 375 / 2.4 | 1997-08 22,979 / 4,202 / 5.5
--   1997-11 24,168 / 4,418 / 5.5 | 1997-12 28,269 / 4,483 / 6.3
SELECT
    DATE_TRUNC('month', trans_date)::DATE                       AS month,
    COUNT(*)                                                    AS num_transactions,
    ROUND(SUM(amount), 0)                                       AS total_amount,
    COUNT(DISTINCT account_id)                                  AS active_accounts,
    ROUND(1.0 * COUNT(*) / COUNT(DISTINCT account_id), 1)       AS transactions_per_account
FROM clean.trans
GROUP BY month
ORDER BY month;


-- 4.3 What customers use their accounts for (transactions by operation)
-- Finding: cash dominates. Cash withdrawals are the most common transaction
-- (41.2%), while cash deposits are fewer (14.8%) but about 3x larger on
-- average (15,430 vs 5,379). Card withdrawals are only 0.8% of transactions:
-- customers barely use cards, a clear opportunity for card offers (Q5).
-- Transfers from other banks average 11,981, likely salaries and pensions.
-- The 17.3% of rows with no operation are interest credited by the bank,
-- with small amounts (average 150).
-- Result: cash withdrawal 434,918 / 41.2% / avg 5,379
--         transfer to other bank 208,283 / 19.7% / 3,229
--         (no operation = interest) 183,114 / 17.3% / 150
--         cash deposit 156,743 / 14.8% / 15,430
--         transfer from other bank 65,226 / 6.2% / 11,981
--         card withdrawal 8,036 / 0.8% / 2,261
SELECT
    operation,
    COUNT(*)                                              AS num_transactions,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)    AS share_pct,
    ROUND(AVG(amount), 0)                                 AS avg_amount
FROM clean.trans
GROUP BY operation
ORDER BY num_transactions DESC;


-- =====================================================================
-- Q5. Which good customers should get a card or loan offer?
-- =====================================================================

-- 5.1 Card ownership: how many accounts have a card?
-- LEFT JOIN keeps accounts without a card (an INNER JOIN would drop them).
-- Finding: only 19.8% of accounts have a card, so about 4 in 5 customers
-- have none. Together with card withdrawals being just 0.8% of transactions
-- (4.3), this is a large untapped market for card offers.
SELECT
    COUNT(DISTINCT a.account_id)                                        AS total_accounts,
    COUNT(DISTINCT a.account_id) FILTER (WHERE c.card_id IS NOT NULL)   AS accounts_with_card,
    ROUND(100.0 * COUNT(DISTINCT a.account_id) FILTER (WHERE c.card_id IS NOT NULL)
          / COUNT(DISTINCT a.account_id), 1)                            AS card_pct
FROM clean.account a
JOIN clean.disp d       ON d.account_id = a.account_id
LEFT JOIN clean.card c  ON c.disp_id = d.disp_id;


-- 5.2 Card offer target list: accounts with no card and no bad loan,
--     by average balance in 1998 (recent behaviour, since the bank is
--     choosing whom to contact now)
-- Finding: 362 accounts have a 1998 average balance above 60k, no card and
-- no bad loan. This band had the lowest loan risk in 3.5 (3.3% bad loans),
-- so it is the safest first target group.
-- Recommendation: offer premium (gold) cards to the 60k+ group first. A
-- standard card could also go to the 40k-60k band, which was still below
-- the average bad-loan rate (9.3% vs 11.1%), since a card is a lower-risk
-- product than a loan.
-- Result (from the dashboard's account_profile view, all 4,500 accounts):
--   offer gold card (60k+) 362 | offer standard card (40k-60k) 755
--   already has card 892 | excluded, bad loan 71 | no offer 2,420
--   Together the two offers reach 1,117 accounts, about 25% of the base.
WITH balance_1998 AS (
    SELECT account_id, AVG(balance) AS avg_balance
    FROM clean.trans
    WHERE trans_date >= '1998-01-01'
    GROUP BY account_id
),
card_accounts AS (
    SELECT DISTINCT d.account_id
    FROM clean.disp d
    JOIN clean.card c ON c.disp_id = d.disp_id
),
bad_loan_accounts AS (
    SELECT account_id
    FROM clean.loan
    WHERE is_bad_loan
)
SELECT
    CASE
        WHEN avg_balance < 20000 THEN '1. under 20k'
        WHEN avg_balance < 40000 THEN '2. 20k-40k'
        WHEN avg_balance < 60000 THEN '3. 40k-60k'
        ELSE '4. 60k+'
    END       AS balance_band,
    COUNT(*)  AS num_accounts
FROM balance_1998
WHERE account_id NOT IN (SELECT account_id FROM card_accounts)
  AND account_id NOT IN (SELECT account_id FROM bad_loan_accounts)
GROUP BY balance_band
ORDER BY balance_band;
