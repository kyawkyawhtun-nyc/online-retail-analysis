-- ============================================================
-- Online Retail KPIs — 04_customer_segments.sql
-- Project 2 of the portfolio plan (UCI Online Retail dataset)
--
-- WHAT THIS DOES
--   Answers the brief's last question: what share of identified
--   customers are NEW versus REPEAT in each month?
--
-- HOW IT WORKS (two steps, two CTEs)
--   Step 1 (first_purchase): for every customer, find the date
--     of their very first order. MIN() does this in one line.
--   Step 2 (monthly_activity): for every customer and every
--     month they bought something, compare that month with their
--     first month. Same month = "new". Later month = "repeat".
--     A customer is counted ONCE per month, even if they placed
--     several orders that month — COUNT(DISTINCT customer_id).
--
-- THE RULE THAT MAKES THE SEGMENTS FAIR
--   New + repeat must add up to the total customers that month,
--   with nobody counted twice. That is why the CASE has only
--   two answers and no ELSE is needed: every active customer
--   either IS in their first month or ISN'T.
--
-- WHO IS LEFT OUT — AND WHY IT IS HONEST TO SAY SO
--   * 1,428 sale orders (132,186 lines) have no CustomerID.
--     They count for revenue, but they can never be new or
--     repeat, because there is no customer to attach them to.
--     The final query shows their share of orders per month,
--     so the reader can see how big this blind spot is.
--   * December 2010 is the FIRST month in the data, so every
--     customer active that month looks "new" (885 of them).
--     Some of them probably bought before Dec 2010 — the data
--     just starts there. That is a limitation to write in the
--     README, not a mistake in the SQL.
--   * December 2011 only has 9 days of data (Dec 1–9), so its
--     new-customer count (41) is small because the month is short.
--
-- EXPECTED ANSWERS (checked in Python, Nov 24, 2026)
--   * Identified customers ever ............ 4,338
--   * Customers who bought in 2+ months .... 2,704
--   * One-month-only customers ............. 1,634
--   * New share falls over time: 100% in Dec 2010, about 56% in
--     Jan 2011, about 19% by Nov 2011 — the shop stops growing
--     mainly by finding new buyers and starts growing by keeping
--     the ones it has. That is the retention story for the memo.
-- ============================================================

-- ---------- Step 1: each customer's first purchase month ----------
WITH first_purchase AS (
  SELECT
    customer_id,
    DATE_TRUNC(MIN(DATE(invoice_date)), MONTH) AS first_month
  FROM online_retail.clean_transactions
  WHERE line_type = 'sale'
    AND customer_id IS NOT NULL
  GROUP BY customer_id
),

-- ---------- Step 2: each customer's active months, labelled ----------
monthly_activity AS (
  SELECT
    DATE_TRUNC(DATE(t.invoice_date), MONTH) AS month,
    t.customer_id,
    -- Same month as their first purchase? Then they are new.
    -- Any later month? Then they are repeat.
    CASE
      WHEN DATE_TRUNC(DATE(t.invoice_date), MONTH) = f.first_month
        THEN 'new'
      ELSE 'repeat'
    END AS segment
  FROM online_retail.clean_transactions AS t
  JOIN first_purchase AS f
    ON t.customer_id = f.customer_id
  WHERE t.line_type = 'sale'
    AND t.customer_id IS NOT NULL
  GROUP BY month, t.customer_id, segment
)

-- ---------- Final answer: new vs repeat customers per month ----------
SELECT
  month,
  COUNT(DISTINCT CASE WHEN segment = 'new' THEN customer_id END)
    AS new_customers,
  COUNT(DISTINCT CASE WHEN segment = 'repeat' THEN customer_id END)
    AS repeat_customers,
  COUNT(DISTINCT customer_id) AS total_customers,
  ROUND(
    SAFE_DIVIDE(
      COUNT(DISTINCT CASE WHEN segment = 'new' THEN customer_id END),
      COUNT(DISTINCT customer_id)
    ) * 100, 1
  ) AS new_share_pct
FROM monthly_activity
GROUP BY month
ORDER BY month;


-- ---------- The blind spot: orders with no CustomerID, per month ----------
-- Run this next to the table above. If unidentified orders were a
-- big share, the new/repeat split would be shaky. Here they are
-- roughly 4–10% of orders each month — worth a caveat, not a
-- reason to distrust the split.
-- WITH monthly_orders AS (
--   SELECT
--     DATE_TRUNC(DATE(invoice_date), MONTH) AS month,
--     COUNT(DISTINCT invoice_no) AS total_orders,
--     COUNT(DISTINCT CASE WHEN customer_id IS NULL THEN invoice_no END)
--       AS unidentified_orders
--   FROM online_retail.clean_transactions
--   WHERE line_type = 'sale'
--   GROUP BY month
-- )
-- SELECT
--   month,
--   total_orders,
--   unidentified_orders,
--   ROUND(SAFE_DIVIDE(unidentified_orders, total_orders) * 100, 1)
--     AS unidentified_share_pct
-- FROM monthly_orders
-- ORDER BY month;
-- Expected: 1,428 unidentified orders out of 19,960 (7.2%).
