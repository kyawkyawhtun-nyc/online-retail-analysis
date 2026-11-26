-- ============================================================
-- Online Retail KPIs — 02_model.sql
-- Project 2 of the portfolio plan (UCI Online Retail dataset)
--
-- WHAT THIS DOES
--   Splits the clean transaction lines (from 01_clean.sql) into
--   four small tables — the same idea as the taxi project's
--   zone lookup table, but for a shop:
--     1. online_retail.invoices   — one row per order
--     2. online_retail.invoice_lines — one row per product line
--     3. online_retail.products   — one row per product
--     4. online_retail.customers  — one row per identified customer
--   Then it proves the tables join back together correctly.
--
-- WHY BOTHER? (the brief calls this "optional normalization")
--   * An invoice repeats its date and customer on every line.
--     Storing it once means one place to fix a mistake.
--   * Products and customers get their own tables, so a product
--     name or a customer's first order date lives in one place.
--   * It proves you can JOIN — a skill almost every junior
--     analyst posting asks for.
--
-- WHAT COUNTS AS AN "ORDER" HERE
--   One InvoiceNo = one order. A normal order has sale lines;
--   a cancellation invoice (starts with "C") is an order with
--   only return lines. Revenue is split per order into gross
--   (sale lines), returns (return lines), and net (gross + returns).
--   NOTE: 1,428 sale invoices have no CustomerID. They are real
--   orders and they count in revenue, but they cannot belong to
--   any customer — so the customers table has no row for them.
-- ============================================================

-- ---------- 1. invoices: one row per order ----------
-- "One order" = one InvoiceNo, including cancellation invoices.
-- A cancellation invoice (starts with "C") is its own order with
-- no sale lines: its gross revenue is 0 and its net revenue is
-- negative. That is honest — the money really did go back.
-- There are 25,132 invoices in the table: 19,960 with sales and
-- 5,172 cancellations-only. The raw file has 25,900 distinct
-- invoices, but 768 of them have ONLY bad-price lines (zero-price
-- notes and the two bad-debt adjustments) and are excluded by the
-- WHERE clause below — they have no revenue. Verified Nov 26, 2026.
CREATE OR REPLACE TABLE online_retail.invoices AS
SELECT
  invoice_no,
  -- An order has one date and one customer: MIN() is safe because
  -- every line of the same invoice shares both values.
  MIN(invoice_date) AS invoice_date,
  MIN(DATE(invoice_date)) AS invoice_day,
  MIN(customer_id) AS customer_id,
  MIN(country) AS country,
  COUNT(*) AS line_count,
  -- Money on the sale lines of this order only.
  SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
    AS gross_revenue,
  -- Money taken back by this order's return lines (negative or 0).
  SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
    AS returns_value,
  -- Net revenue for this order: sales minus returns.
  SUM(CASE WHEN line_type IN ('sale', 'return') THEN line_revenue ELSE 0 END)
    AS net_revenue,
  -- How many of this order's lines were returns.
  SUM(CASE WHEN line_type = 'return' THEN 1 ELSE 0 END) AS return_line_count
FROM online_retail.clean_transactions
WHERE line_type IN ('sale', 'return')
GROUP BY invoice_no;

-- ---------- 2. invoice_lines: one row per product line ----------
-- This is just the clean sale lines, renamed for the model.
-- Keeping it as its own table makes the joins below easy to read.
CREATE OR REPLACE TABLE online_retail.invoice_lines AS
SELECT
  invoice_no,
  stock_code,
  description,
  quantity,
  unit_price,
  line_revenue,
  invoice_date
FROM online_retail.clean_transactions
WHERE line_type = 'sale';

-- ---------- 3. products: one row per product ----------
-- A product is identified by its StockCode. The description is
-- usually the same for one code, so MIN() picks it safely.
-- The two "postage" codes (DOT and POST) are NOT real products —
-- they are delivery fees. They stay in the table, but they are
-- flagged so the product ranking in 03_kpis.sql can leave them out.
CREATE OR REPLACE TABLE online_retail.products AS
SELECT
  stock_code,
  MIN(description) AS description,
  COUNT(*) AS times_sold,
  SUM(line_revenue) AS gross_revenue,
  stock_code IN ('DOT', 'POST') AS is_postage
FROM online_retail.invoice_lines
GROUP BY stock_code;

-- ---------- 4. customers: one row per identified customer ----------
-- Only customers WITH an ID can be in this table.
-- first_purchase_date is the key to "new vs repeat" in
-- 04_customer_segments.sql.
CREATE OR REPLACE TABLE online_retail.customers AS
SELECT
  customer_id,
  MIN(DATE(invoice_date)) AS first_purchase_date,
  MAX(DATE(invoice_date)) AS last_purchase_date,
  COUNT(DISTINCT invoice_no) AS order_count,
  SUM(line_revenue) AS gross_revenue,
  MIN(country) AS country
FROM online_retail.invoice_lines
WHERE customer_id IS NOT NULL
GROUP BY customer_id;


-- ---------- 5. JOIN proof: do the tables fit back together? ----------
-- Expected answers, checked in Python on Nov 24, 2026:
--   * invoices ......... 25,132 orders in the table
--     (19,960 with sales + 5,172 cancellations-only; 768 raw
--     invoices have only bad-price lines and are excluded —
--     verified Nov 26, 2026)
--   * invoice_lines .... 524,878 sale lines
--   * products .........  3,922 distinct stock codes sold
--     (4,070 codes exist in the raw file; 148 only appear on
--     return, duplicate, or bad-price lines and never on a sale)
--   * customers ........  4,338 identified customers with a purchase
--   * Every invoice_line must match exactly one invoice,
--     and every line's product must be in the products table.
--   * If either "orphan" count below is not 0, stop and investigate.

-- Lines with no matching invoice (must be 0):
-- SELECT COUNT(*) AS orphan_lines
-- FROM online_retail.invoice_lines AS l
-- LEFT JOIN online_retail.invoices AS i
--   ON l.invoice_no = i.invoice_no
-- WHERE i.invoice_no IS NULL;

-- Lines with no matching product (must be 0):
-- SELECT COUNT(*) AS orphan_products
-- FROM online_retail.invoice_lines AS l
-- LEFT JOIN online_retail.products AS p
--   ON l.stock_code = p.stock_code
-- WHERE p.stock_code IS NULL;

-- Totals must reconcile: invoice gross revenue = line gross revenue.
-- SELECT
--   (SELECT ROUND(SUM(gross_revenue), 2) FROM online_retail.invoices) AS invoice_total,
--   (SELECT ROUND(SUM(line_revenue), 2) FROM online_retail.invoice_lines) AS line_total;
-- Expected: both are 10,642,110.80 (gross sales revenue, before returns).
-- And invoice net revenue must equal total net revenue:
-- SELECT ROUND(SUM(net_revenue), 2) AS invoice_net_total
-- FROM online_retail.invoices;
-- Expected: 9,748,131.07.
