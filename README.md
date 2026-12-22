# Bank Customer & Loan Risk Analysis

End-to-end analysis of a real, anonymised retail bank dataset with **PostgreSQL** and **Power BI**: from raw files to a credit-policy recommendation with its impact measured.

![Credit Policy page](images/credit_policy.png)

## Summary

The bank lost money on **76 of its 682 loans (11.1%)**. I looked for what separates good borrowers from bad ones, using only information the bank had when it granted each loan.

- **Loan size and account balance are the strongest risk signals.** Loans over 200k went bad 18.9% of the time vs 4.0% under 50k. Borrowers with a 20k–40k average balance before the loan went bad about 4x as often as those above 60k.
- **A simple rule would cover 41% of the money lost.** Extra checks for loans of 200k+ to clients with an average balance under 40k would flag just **9% of loans**, but catch **26% of bad loans** and **41% of the money in bad loans** (6.44M of 15.58M).
- **Region and loan duration matter much less**, and several regional differences rest on samples too small to trust.
- **Only 19.8% of accounts have a card**, and card payments are under 1% of transactions. I identified **1,117 low-risk customers** (about a quarter of the base) for a gold or standard card offer.

## Dashboard

Four pages, each opening with its main conclusion.

| Overview | Loan Risk |
|---|---|
| ![Overview](images/overview.png) | ![Loan Risk](images/loan_risk.png) |

| Opportunities | Credit Policy |
|---|---|
| ![Opportunities](images/opportunities.png) | ![Credit Policy](images/credit_policy.png) |

## Business questions

1. Who are the bank's customers?
2. How healthy is the loan portfolio?
3. What separates good borrowers from bad ones?
4. How do customers use their accounts?
5. Which good customers should get a card offer?

Plus a final step: **what credit rule should the bank apply, and what would it be worth?**

## Approach

```mermaid
flowchart LR
    A[8 raw CSV files] --> B[raw schema<br/>loaded as text]
    B --> C[clean schema<br/>types, translations, keys]
    C --> D[analysis queries<br/>5 business questions]
    C --> E[report schema<br/>dashboard-ready views]
    E --> F[Power BI dashboard<br/>4 pages]
```

| Step | File | What it does |
|---|---|---|
| 1. Load | [`sql/01_load_raw.sql`](sql/01_load_raw.sql) | Loads the 8 files untouched into a `raw` schema, every column as text |
| 2. Clean | [`sql/02_clean.sql`](sql/02_clean.sql) | Converts dates (`930705` → 1993-07-05) and numbers, translates Czech codes to English, decodes gender and birth date from the client birth number, adds primary and foreign keys |
| 3. Analyse | [`sql/03_analysis.sql`](sql/03_analysis.sql) | 15 queries answering the business questions, each with its finding written above it |
| 4. Report | [`sql/04_report_views.sql`](sql/04_report_views.sql) | Four views shaped for the dashboard, so the 1M-row transaction table stays in the database |
| 5. Visualise | [`dashboard/bank_dashboard.pbix`](dashboard/bank_dashboard.pbix) | Power BI dashboard with DAX measures, a calculated column for the credit rule and a conditional-format risk matrix |

## Data model

```mermaid
erDiagram
    DISTRICT ||--o{ ACCOUNT : "located in"
    DISTRICT ||--o{ CLIENT : "lives in"
    ACCOUNT ||--o{ DISP : "has"
    CLIENT ||--o{ DISP : "has"
    DISP ||--o| CARD : "issued"
    ACCOUNT ||--o{ LOAN : "takes"
    ACCOUNT ||--o{ ORDERS : "sets up"
    ACCOUNT ||--o{ TRANS : "records"

    DISTRICT {
        int district_id PK
        text district_name
        text region
        int avg_salary
    }
    ACCOUNT {
        int account_id PK
        int district_id FK
        date open_date
    }
    CLIENT {
        int client_id PK
        int district_id FK
        text gender
        date birth_date
    }
    DISP {
        int disp_id PK
        int client_id FK
        int account_id FK
        text disp_type
    }
    CARD {
        int card_id PK
        int disp_id FK
        text card_type
    }
    LOAN {
        int loan_id PK
        int account_id FK
        date loan_date
        numeric amount
        int duration_months
        bool is_bad_loan
    }
    ORDERS {
        int order_id PK
        int account_id FK
        numeric amount
    }
    TRANS {
        int trans_id PK
        int account_id FK
        date trans_date
        text trans_type
        numeric amount
        numeric balance
    }
```

4,500 accounts · 5,369 clients · 682 loans · 892 cards · 1,056,320 transactions (1993–1998).

## Key findings

**Loan risk**

| Factor | Finding |
|---|---|
| Loan size | Bad-loan rate rises from 4.0% (under 50k) to 18.9% (200k+). The 200k+ band is 27% of loans but 46% of bad loans. |
| Balance before the loan | 13.9% bad at a 20k–40k average balance, 9.3% at 40k–60k, 3.3% above 60k. The simple average differed by only 15% between good and bad borrowers: banding showed how strong the effect really is. |
| Size × balance | Loans of 200k+ to clients with an average balance under 40k: 62 loans, 20 bad (32%, almost 3x the average). |
| Region | From 15.8% (west Bohemia) to 1.6% (north Bohemia), but regions hold only 57–129 loans each, and north Bohemia's 1.6% is a single bad loan. The most credible high-risk signal is north Moravia: 15.4% on 117 loans. |
| Duration | 12-month loans look safest (8.4% vs about 12%), but the gap is small and longer loans were more often still running when the data ends. |

**Credit policy simulation**

| | Rule A: 200k+, balance < 40k | Rule B: 100k+, balance < 40k |
|---|---|---|
| Loans flagged | 62 (9%) | 135 (20%) |
| Bad loans caught | 20 of 76 (26.3%) | 33 of 76 (43.4%) |
| Share of flagged loans that are bad | 32% | 24% |
| Money in bad loans covered | 41.3% | — |

Rule B's extra 73 loans contain only 13 bad ones (18%), barely above the 11.1% average. **Recommendation: Rule A.** It means extra checks (collateral, proof of income), not rejection, so the 42 good clients it flags are reviewed, not lost.

**Customers and accounts**

- Transactions grew over 100x from 1993 to 1998, but active accounts grew about 47x: the growth came mostly from new accounts. Each account settled at about 5–5.5 transactions a month, with a peak every December.
- Cash dominates: cash withdrawals are 41.2% of transactions, card withdrawals just 0.8%.
- Card offer segments: **362 gold** (1998 balance above 60k, no card, no bad loan) and **755 standard** (40k–60k).

## Methodology notes

- **No look-ahead bias.** Risk factors use only transactions *before* each loan date. Using later data would mix in the symptoms of default (balances falling after a client stops paying) and make the analysis look far better than anything the bank could use.
- **Small samples are flagged, not hidden.** Cells with fewer than about 10 loans are shown with their counts and not used to build rules.
- **Bad loan** = status B (finished, not paid) or D (running, client in debt).

## How to reproduce

1. Download the dataset (see [Data](#data)) into a `data/` folder.
2. Create a PostgreSQL database called `bank`.
3. Run the scripts in `sql/` in order (01 → 04). Update the file paths in `01_load_raw.sql` first.
4. Open `dashboard/bank_dashboard.pbix` in Power BI Desktop and point the data source to your database.

## Data

The **Berka dataset** from the PKDD'99 Discovery Challenge: real, anonymised data from a Czech bank, 1993–1998. It is not included in this repository because of its size; it is available on Kaggle (search "Berka dataset").

## Tools

PostgreSQL · SQL (joins, CTEs, window functions) · Power BI · DAX · pgAdmin


---

**Albert Piscanu** · [GitHub](https://github.com/albertpiscanu)
