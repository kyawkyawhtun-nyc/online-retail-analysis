-- ============================================================
-- Online Retail KPIs — 01_clean.sql
-- Project 2 of the portfolio plan (UCI Online Retail dataset)
--
-- WHAT THIS DOES
--   Takes the raw uploaded table and builds two tables:
--     1. online_retail.clean_transactions
--        One row per real transaction line, with flags and
--        line revenue. This is the table every later script uses.
--     2. online_retail.audit_excluded_rows
--        Every row that was left OUT of the KPI numbers, with the
--        reason why. Nothing is deleted silently.
--
-- BEFORE YOU RUN THIS
--   1. In the BigQuery console, create a dataset called
--      "online_retail" (in your own project).
--   2. Upload data/online_retail.csv as a table called
--      "raw_transactions" (BigQuery cannot read .xlsx directly,
--      so the CSV copy is the one to upload).
--      Columns: InvoiceNo (STRING), StockCode (STRING),
--      Description (STRING), Quantity (INTEGER),
--      InvoiceDate (TIMESTAMP), UnitPrice (FLOAT),
--      CustomerID (INTEGER, nullable), Country (STRING).
--   3. Run this whole file. It creates both tables.
--
-- DEFINITIONS (used by every later script — write them down once)
--   line_revenue  = Quantity * UnitPrice
--   A "sale" line      = NOT a cancellation, Quantity > 0, UnitPrice > 0
--   A "return" line    = a cancellation OR Quantity < 0
--   Gross sales revenue = SUM(line_revenue) over sale lines
--   Returns value       = SUM(line_revenue) over return lines
--   Net revenue         = gross sales revenue + returns value
--   All money is in GBP (pounds). The retailer is UK-based.
--
-- WHAT THE PROFILE FOUND (checked Nov 24, 2026, 541,909 rows)
--   * 5,268 exact duplicate lines (same invoice, product, qty,
--     price, date, customer). Kept the first copy, rest go to audit.
--   * 9,288 cancellation lines (InvoiceNo starts with "C").
--     All of them have a negative quantity — they are returns.
--   * 1,336 more negative-quantity lines that are NOT on a
--     "C" invoice. They are returns too (same customer, same
--     product, opposite quantity — e.g. invoice 581483 sold
--     80,995 units, invoice C581484 took 80,995 back).
--   * 2,515 zero-price lines. Most are notes ("check", "damages",
--     "found") with no description, or a missing description.
--     They add £0, so they cannot change revenue — but 1,174 of
--     them are otherwise normal-looking sale lines, so they are
--     listed in the audit instead of being dropped silently.
--   * 2 negative-price lines: invoices A563186 and A563187,
--     "Adjust bad debt", £-11,062.06 each. These are accounting
--     adjustments, not sales, so they stay out of net revenue
--     (and are listed in the audit).
--   * 135,080 lines (24.93%) have no CustomerID. They still count
--     for revenue, but they can never be "new" or "repeat"
--     customers — see 04_customer_segments.sql.
-- ============================================================

-- ---------- Step 1: standardize the raw fields ----------
-- TRIM removes stray spaces. UPPER is NOT used on Country on
-- purpose: country names are already consistent ("United Kingdom",
-- "Germany", ...), so changing the case would only hide real values.
CREATE OR REPLACE TABLE online_retail.clean_transactions AS
WITH standardized AS (
  SELECT
    TRIM(InvoiceNo) AS invoice_no,
    TRIM(StockCode) AS stock_code,
    TRIM(Description) AS description,
    Quantity AS quantity,
    InvoiceDate AS invoice_date,
    UnitPrice AS unit_price,
    CustomerID AS customer_id,
    TRIM(Country) AS country,

    -- A cancellation invoice always starts with "C".
    -- STARTS_WITH is BigQuery's way to test the first letter.
    STARTS_WITH(TRIM(InvoiceNo), 'C') AS is_cancellation,

    -- A return is any line that takes stock back: negative qty.
    -- Every "C" line is also a return, but 1,336 returns have no "C".
    Quantity < 0 AS is_return,

    -- Line revenue. Negative for returns, which is what we want:
    -- adding returns to sales gives net revenue.
    Quantity * UnitPrice AS line_revenue
  FROM online_retail.raw_transactions
),

-- ---------- Step 2: remove exact duplicates ----------
-- Two lines are "exact duplicates" when EVERY column matches.
-- ROW_NUMBER() numbers the copies 1, 2, 3... and we keep only #1.
-- PARTITION BY lists all columns, so only truly identical rows
-- share a number. NULL CustomerIDs count as equal to each other
-- inside PARTITION BY, which is what we want here.
deduped AS (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY
        invoice_no, stock_code, description, quantity,
        invoice_date, CAST(unit_price AS STRING), customer_id, country
      ORDER BY invoice_date
    ) AS duplicate_number
  FROM standardized
)

SELECT
  invoice_no,
  stock_code,
  description,
  quantity,
  invoice_date,
  unit_price,
  customer_id,
  country,
  is_cancellation,
  is_return,
  line_revenue,

  -- One label that says which bucket this line belongs to.
  -- A line can only be in ONE bucket — this is checked in the audit.
  -- Duplicates are already gone (see the WHERE clause below),
  -- so only three labels can appear here.
  CASE
    WHEN is_cancellation OR is_return THEN 'return'
    WHEN unit_price <= 0 THEN 'bad_price'
    ELSE 'sale'
  END AS line_type
FROM deduped
-- Keep only the first copy of each exact duplicate.
-- The other copies live in the audit table, not here.
WHERE duplicate_number = 1;


-- ---------- Step 3: the audit table ----------
-- Same logic as above, but keeping ONLY the rows that are NOT sales,
-- plus the reason each one was left out of the KPI numbers.
-- Check: sale + return + duplicate + bad_price rows must add up to
-- the raw row count (541,909). If they do not, something is wrong.
CREATE OR REPLACE TABLE online_retail.audit_excluded_rows AS
WITH standardized AS (
  SELECT
    TRIM(InvoiceNo) AS invoice_no,
    TRIM(StockCode) AS stock_code,
    TRIM(Description) AS description,
    Quantity AS quantity,
    InvoiceDate AS invoice_date,
    UnitPrice AS unit_price,
    CustomerID AS customer_id,
    TRIM(Country) AS country,
    STARTS_WITH(TRIM(InvoiceNo), 'C') AS is_cancellation,
    Quantity < 0 AS is_return,
    Quantity * UnitPrice AS line_revenue
  FROM online_retail.raw_transactions
),
deduped AS (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY
        invoice_no, stock_code, description, quantity,
        invoice_date, CAST(unit_price AS STRING), customer_id, country
      ORDER BY invoice_date
    ) AS duplicate_number
  FROM standardized
)
SELECT
  invoice_no,
  stock_code,
  description,
  quantity,
  invoice_date,
  unit_price,
  customer_id,
  country,
  line_revenue,
  CASE
    WHEN duplicate_number > 1 THEN 'duplicate: exact copy of another line'
    WHEN is_cancellation THEN 'return: cancellation invoice (starts with C)'
    WHEN is_return THEN 'return: negative quantity, no C invoice'
    WHEN unit_price = 0 THEN 'bad_price: zero price, adds £0 to revenue'
    WHEN unit_price < 0 THEN 'bad_price: negative price (bad-debt adjustment)'
  END AS exclusion_reason
FROM deduped
WHERE
  duplicate_number > 1
  OR is_cancellation
  OR is_return
  OR unit_price <= 0;


-- ---------- Step 4: reconciliation checks (run these, read the answers) ----------
-- Expected answers, checked in Python on Nov 24, 2026:
--   raw rows ........... 541,909
--   clean rows ......... 536,641  (541,909 - 5,268 duplicates)
--   sale lines ......... 524,878
--   return lines .......  10,587  (9,251 cancellations + 1,336 other returns)
--   bad_price lines ....   1,176  (1,174 zero-price + 2 bad-debt rows)
--   audit rows .........  17,031  (5,268 + 10,587 + 1,176)
--   524,878 + 10,587 + 1,176 = 536,641  ✓
--   536,641 + 5,268 = 541,909           ✓

-- SELECT 'raw' AS source, COUNT(*) AS row_count FROM online_retail.raw_transactions
-- UNION ALL
-- SELECT 'clean', COUNT(*) FROM online_retail.clean_transactions
-- UNION ALL
-- SELECT 'audit', COUNT(*) FROM online_retail.audit_excluded_rows;

-- SELECT line_type, COUNT(*) AS lines
-- FROM online_retail.clean_transactions
-- GROUP BY line_type
-- ORDER BY lines DESC;
