-- ============================================================
-- Online Retail KPIs — 03_kpis.sql
-- Project 2 of the portfolio plan (UCI Online Retail dataset)
--
-- WHAT THIS DOES
--   Answers the KPI questions from the brief, all from the
--   clean table built in 01_clean.sql:
--     Q1. Monthly net revenue trend — which months move most?
--     Q2. Which products and customers make the most revenue?
--     Q3. How does average order value (AOV) change by month?
--     Q4. (answered in 04_customer_segments.sql — new vs repeat)
--
-- HOW TO RUN THIS FILE
--   BigQuery runs ONE statement at a time, and a WITH block only
--   belongs to the statement right after it. So the "monthly"
--   starting point is repeated inside Q1, Q3, and the totals
--   check. Run the queries one at a time and compare each answer
--   with the headline numbers below. (Repeating one shared
--   definition in each query is normal — it keeps every query
--   readable on its own.)
--
-- DEFINITIONS (same as 01_clean.sql — one definition everywhere)
--   Net revenue = gross sales revenue + returns value
--     gross = SUM(line_revenue) over sale lines
--     returns = SUM(line_revenue) over return lines (negative)
--   AOV = net revenue / COUNT(DISTINCT sale InvoiceNo)
--   An "order" = one distinct sale InvoiceNo.
--   All money is in GBP.
--
-- HEADLINE ANSWERS (checked in Python, Nov 24, 2026 — use these
-- to check your BigQuery results; if a number differs, the SQL
-- or the upload is wrong, not the answer):
--   Total net revenue ..... £9,748,131.07
--   Gross sales revenue ... £10,642,110.80
--   Returns value ......... £-893,979.73
--   Total sale orders ..... 19,960
--   Identified customers .. 4,338
--   Overall AOV (net) ..... £488.38
--   Best month ............ Nov 2011 — £1,456,145.80 (2,769 orders)
--   Weakest full month .... Apr 2011 — £492,367.84
--   Dec 2011 looks weakest (£432,701.06) but it is NOT a full
--   month: the data stops on Dec 9, 2011, so it only has 9 days.
--   Top real product ...... REGENCY CAKESTAND 3 TIER — £164,459.49
--     (DOTCOM POSTAGE is higher at £206,245.48, but postage is a
--     delivery fee, not a product — see Query 2.)
--   Top customer .......... Customer 14646 — £279,489.02
-- ============================================================

-- ---------- Q1. Monthly net revenue trend ----------
-- DATE_TRUNC cuts each invoice date down to the first day of its
-- month: 2011-11-15 -> 2011-11-01.
-- LAG() looks at the previous row's value, so the change column
-- is "this month minus last month". The first month has no
-- previous month, so its change is NULL — that is correct,
-- not an error.
WITH monthly AS (
  SELECT
    DATE_TRUNC(DATE(invoice_date), MONTH) AS month,
    SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
      AS gross_revenue,
    SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
      AS returns_value,
    SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
      + SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
      AS net_revenue,
    COUNT(DISTINCT CASE WHEN line_type = 'sale' THEN invoice_no END)
      AS orders
  FROM online_retail.clean_transactions
  -- bad_price lines add £0 (or are bad-debt adjustments), so they
  -- are left out of revenue on purpose. They are in the audit table.
  WHERE line_type IN ('sale', 'return')
  GROUP BY month
)
SELECT
  month,
  ROUND(net_revenue, 2) AS net_revenue_gbp,
  ROUND(gross_revenue, 2) AS gross_revenue_gbp,
  ROUND(returns_value, 2) AS returns_value_gbp,
  orders,
  ROUND(net_revenue - LAG(net_revenue) OVER (ORDER BY month), 2)
    AS change_vs_last_month_gbp,
  ROUND(
    SAFE_DIVIDE(
      net_revenue - LAG(net_revenue) OVER (ORDER BY month),
      LAG(net_revenue) OVER (ORDER BY month)
    ) * 100, 1
  ) AS change_vs_last_month_pct
FROM monthly
ORDER BY month;


-- ---------- Q2a. Top 10 products by net revenue ----------
-- Two things to notice:
--   * Postage codes (DOT, POST) are delivery fees, not products.
--     They are shown here with a flag so the reader can see them,
--     and the second query below leaves them out.
--   * A product's net revenue = its sales minus its returns.
SELECT
  stock_code,
  MIN(description) AS description,
  ROUND(SUM(line_revenue), 2) AS net_revenue_gbp,
  SUM(CASE WHEN line_type = 'sale' THEN 1 ELSE 0 END) AS sale_lines,
  MAX(CASE WHEN stock_code IN ('DOT', 'POST') THEN 'postage, not a product' END)
    AS note
FROM online_retail.clean_transactions
WHERE line_type IN ('sale', 'return')
GROUP BY stock_code
ORDER BY net_revenue_gbp DESC
LIMIT 10;

-- Same ranking, postage removed — the "real products" top 10.
-- SELECT
--   stock_code,
--   MIN(description) AS description,
--   ROUND(SUM(line_revenue), 2) AS net_revenue_gbp
-- FROM online_retail.clean_transactions
-- WHERE line_type IN ('sale', 'return')
--   AND stock_code NOT IN ('DOT', 'POST')
-- GROUP BY stock_code
-- ORDER BY net_revenue_gbp DESC
-- LIMIT 10;


-- ---------- Q2b. Top 10 customers by net revenue ----------
-- Only customers WITH an ID can be ranked. The 1,428 sale orders
-- with no CustomerID are real orders, but they belong to nobody.
SELECT
  customer_id,
  COUNT(DISTINCT invoice_no) AS orders,
  ROUND(SUM(line_revenue), 2) AS net_revenue_gbp
FROM online_retail.clean_transactions
WHERE line_type IN ('sale', 'return')
  AND customer_id IS NOT NULL
GROUP BY customer_id
ORDER BY net_revenue_gbp DESC
LIMIT 10;


-- ---------- Q3. Average order value (AOV) by month ----------
-- SAFE_DIVIDE returns NULL instead of an error if the bottom
-- number is 0. Here orders is never 0, but SAFE_DIVIDE is a
-- good habit for KPI work.
-- Expected shape: AOV sits between £395.16 (Apr 2011) and
-- £553.94 (Sep 2011), and rises in Sep–Nov 2011 as Christmas
-- orders get bigger.
WITH monthly AS (
  SELECT
    DATE_TRUNC(DATE(invoice_date), MONTH) AS month,
    SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
      AS gross_revenue,
    SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
      AS returns_value,
    SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
      + SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
      AS net_revenue,
    COUNT(DISTINCT CASE WHEN line_type = 'sale' THEN invoice_no END)
      AS orders
  FROM online_retail.clean_transactions
  WHERE line_type IN ('sale', 'return')
  GROUP BY month
)
SELECT
  month,
  orders,
  ROUND(net_revenue, 2) AS net_revenue_gbp,
  ROUND(SAFE_DIVIDE(net_revenue, orders), 2) AS aov_net_gbp,
  ROUND(SAFE_DIVIDE(gross_revenue, orders), 2) AS aov_gross_gbp
FROM monthly
ORDER BY month;


-- ---------- Totals check (run this first if anything looks off) ----------
-- WITH monthly AS (
--   SELECT
--     DATE_TRUNC(DATE(invoice_date), MONTH) AS month,
--     SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
--       AS gross_revenue,
--     SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
--       AS returns_value,
--     SUM(CASE WHEN line_type = 'sale' THEN line_revenue ELSE 0 END)
--       + SUM(CASE WHEN line_type = 'return' THEN line_revenue ELSE 0 END)
--       AS net_revenue,
--     COUNT(DISTINCT CASE WHEN line_type = 'sale' THEN invoice_no END)
--       AS orders
--   FROM online_retail.clean_transactions
--   WHERE line_type IN ('sale', 'return')
--   GROUP BY month
-- )
-- SELECT
--   ROUND(SUM(net_revenue), 2) AS total_net_revenue_gbp,
--   ROUND(SUM(gross_revenue), 2) AS total_gross_revenue_gbp,
--   ROUND(SUM(returns_value), 2) AS total_returns_gbp,
--   SUM(orders) AS total_orders
-- FROM monthly;
-- Expected: 9,748,131.07 | 10,642,110.80 | -893,979.73 | 19,960
