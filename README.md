# Online Retail Sales KPIs

Sales KPI analysis of a UK online retailer, Dec 2010 – Dec 2011, in BigQuery SQL.

**Headline:** I built a repeatable sales KPI report that explains revenue trends, customer value, and where the retailer should focus retention efforts.

| KPI | Value |
| --- | --- |
| Net revenue | £9,748,131.07 |
| Gross sales revenue | £10,642,110.80 |
| Returns value | £-893,979.73 |
| Sale orders | 19,960 |
| Identified customers | 4,338 |
| Average order value (net) | £488.38 |
| Best month | Nov 2011 — £1,456,145.80 (2,769 orders) |
| Weakest full month | Apr 2011 — £492,367.84 |
| Top real product | REGENCY CAKESTAND 3 TIER — £164,459.49 |
| Top customer | Customer 14646 — £279,489.02 (76 orders) |
| New-customer share | 100% (Dec 2010) → 56.3% (Jan 2011) → 19.4% (Nov 2011) |

All money in GBP (£). Portfolio page: https://kyawkyawhtun-nyc.github.io/kyaw-portfolio/projects/online-retail/

## The question

How is a UK online retailer actually performing — which months move, which products and customers drive revenue, and is growth coming from new buyers or from keeping the ones it has?

## Data

- **Source:** UCI Machine Learning Repository, "Online Retail" — https://archive.ics.uci.edu/ml/datasets/Online+Retail (CC BY 4.0)
- **Direct file:** https://archive.ics.uci.edu/ml/machine-learning-databases/00352/Online%20Retail.xlsx
- **Rows:** 541,909 transaction lines, Dec 1, 2010 08:26 → Dec 9, 2011 12:50
- **Columns:** InvoiceNo, StockCode, Description, Quantity, InvoiceDate, UnitPrice, CustomerID, Country

The raw files are not committed here (47 MB CSV). Download the .xlsx from UCI, convert it to CSV, and load it into BigQuery as dataset `online_retail`, table `raw_transactions` (541,909 rows).

## How to run

Run the scripts in order against the `online_retail` dataset in BigQuery. Each script is a complete, runnable query.

1. `sql/01_clean.sql` — standardize the raw table, flag cancellations/returns, remove exact duplicates, build `clean_transactions` (536,641 rows) and `audit_excluded_rows` (17,031 rows).
2. `sql/02_model.sql` — build the four-table model: `invoices` (25,132), `invoice_lines` (524,878), `products` (3,922), `customers` (4,338), with JOIN-proof checks.
3. `sql/03_kpis.sql` — monthly revenue, top products, top customers, AOV by month.
4. `sql/04_customer_segments.sql` — new vs repeat customers per month, plus the unidentified-orders blind spot.

## Cleaning rules

- Exact duplicates removed with `ROW_NUMBER()` — 5,268 extra copies.
- Cancellation invoices (numbers starting with "C") flagged as returns — 9,288 lines.
- Negative-quantity lines without a "C" invoice flagged as returns too — 1,336 more.
- Zero-price lines and two bad-debt adjustments (£-11,062.06 each) kept out of revenue — 1,176 lines.
- `line_revenue = Quantity × UnitPrice`, negative for returns, so net revenue is gross plus returns.

Reconciliation: raw 541,909 − duplicates 5,268 = clean 536,641 = 524,878 sale lines + 10,587 return lines + 1,176 bad-price lines.

Two things the run caught live: BigQuery refuses FLOAT64 columns in `PARTITION BY` (fixed with `CAST(unit_price AS STRING)`), and the invoices table holds 25,132 orders, not 25,900 — 768 invoices contain only zero-price note lines and have no revenue (verified with a check query: 25,132 + 768 = 25,900).

## What the sales show

- **Seasonality:** revenue nearly triples from April 2011 (£492,368) to November 2011 (£1,456,146). The Christmas ramp starts in September (+44.6% on August), then October (+5.1%) and November (+36.2%).
- **Returns:** £893,980 over the year. January 2011 alone took back £131,363 — the worst month for returns, right after Christmas.
- **Products:** DOTCOM POSTAGE ranks first (£206,245.48) but is a delivery fee, not a product. The real top product is the Regency Cakestand 3 Tier (£164,459.49) across 2,007 lines.
- **Customers:** customer 14646 is worth £279,489.02 (76 orders). Customer 14911 is the most frequent buyer — 248 orders, £132,458.73 — lots of small orders.
- **AOV:** £395.16 (April 2011) to £553.94 (September 2011); overall £488.38.
- **Retention:** new customers fall from 100% of active buyers (Dec 2010, the first month in the data) to 19.4% by Nov 2011. 2,704 of 4,338 customers bought in two or more months; 1,634 bought in one month only. Growth now comes from keeping buyers, not finding new ones.

## Recommendations

1. Stock up before September, not November — the ramp starts in September.
2. Retention is the growth engine — win back the 1,634 one-month-only customers and protect the top accounts.
3. Attack the January returns spike.
4. Lift the low months with bundles — April AOV is £395.16 against £553.94 in September.
5. Close the customer blind spot — 1,428 orders (7.2%) have no CustomerID, so they count in revenue but can never be new or repeat.

## Files

| File | What it is |
| --- | --- |
| `sql/01_clean.sql` | Cleaning + audit table |
| `sql/02_model.sql` | Four-table model + JOIN proofs |
| `sql/03_kpis.sql` | Monthly revenue, top products/customers, AOV |
| `sql/04_customer_segments.sql` | New vs repeat customers + blind spot |
| `Online_Retail_KPI_Workbook.xlsx` | KPI workbook: 7 sheets, 3 charts |
| `Online_Retail_Recommendation_Memo.docx` | One-page recommendation memo |

## Notes and limitations

- December 2011 covers 9 days only (data stops Dec 9) — never compare it with full months.
- December 2010 is the first month in the data, so every customer then looks "new".
- DOTCOM POSTAGE (£206,245.48) and POSTAGE (£66,230.64) are delivery fees, not products.
- 1,428 sale orders (7.2%) have no CustomerID.
- Two "Adjust bad debt" rows (£-11,062.06 each) are accounting adjustments, not sales.
