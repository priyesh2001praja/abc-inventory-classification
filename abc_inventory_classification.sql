-- ============================================================
-- ABC INVENTORY CLASSIFICATION — OLIST BRAZILIAN E-COMMERCE
-- PostgreSQL | Author: Priyesh | Dataset: 245K+ rows, 4 tables
-- ============================================================
-- OBJECTIVE:
--   Classify all 32,951 unique SKUs into A/B/C tiers using
--   Pareto logic (cumulative revenue %). Output a full
--   product classification table + 3-row executive summary.
-- ============================================================


-- ============================================================
-- STEP 1: RAW REVENUE AGGREGATION
-- Join orders → order_items → products to compute
-- total revenue per SKU across all completed orders
-- ============================================================

WITH sku_revenue AS (
    SELECT
        p.product_id,
        p.product_category_name                     AS category,
        COUNT(DISTINCT oi.order_id)                 AS total_orders,
        SUM(oi.price + oi.freight_value)            AS total_revenue
    FROM order_items oi
    JOIN orders o
        ON oi.order_id = o.order_id
    JOIN products p
        ON oi.product_id = p.product_id
    WHERE
        o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY
        p.product_id,
        p.product_category_name
),


-- ============================================================
-- STEP 2: RANK + CUMULATIVE REVENUE %
-- Window function: rank SKUs by revenue descending,
-- compute cumulative % using SUM() OVER (ORDER BY ...)
-- ============================================================

ranked AS (
    SELECT
        product_id,
        category,
        total_orders,
        ROUND(total_revenue::NUMERIC, 2)            AS total_revenue,

        -- Rank each SKU by revenue (1 = highest revenue)
        RANK() OVER (
            ORDER BY total_revenue DESC
        )                                           AS revenue_rank,

        -- Cumulative revenue as % of grand total
        ROUND(
            100.0 * SUM(total_revenue) OVER (
                ORDER BY total_revenue DESC
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) / SUM(total_revenue) OVER (),
        2)                                          AS cumulative_pct
    FROM sku_revenue
),


-- ============================================================
-- STEP 3: ABC CLASSIFICATION
-- A = top 80% cumulative revenue  → high-priority SKUs
-- B = 80–95% cumulative revenue   → moderate-priority SKUs
-- C = 95–100% cumulative revenue  → low-priority SKUs
-- ============================================================

classified AS (
    SELECT
        product_id,
        category,
        total_orders,
        total_revenue,
        revenue_rank,
        cumulative_pct,
        CASE
            WHEN cumulative_pct <= 80  THEN 'A'
            WHEN cumulative_pct <= 95  THEN 'B'
            ELSE                            'C'
        END                                         AS abc_class
    FROM ranked
)


-- ============================================================
-- FINAL OUTPUT: FULL 32,951-ROW CLASSIFICATION TABLE
-- ============================================================

SELECT
    product_id,
    COALESCE(category, 'uncategorized')             AS category,
    total_orders,
    total_revenue,
    revenue_rank,
    cumulative_pct,
    abc_class,

    -- Procurement policy recommendation per tier
    CASE abc_class
        WHEN 'A' THEN 'Tight safety stock, weekly cycle count, dedicated buyer'
        WHEN 'B' THEN 'Standard reorder points, monthly review, buffer stock'
        WHEN 'C' THEN 'Consolidate suppliers, extend reorder interval, rationalize'
    END                                             AS procurement_policy

FROM classified
ORDER BY revenue_rank;


-- ============================================================
-- EXECUTIVE SUMMARY: 3-ROW PARETO INSIGHT
-- ============================================================

SELECT
    abc_class                                       AS tier,
    COUNT(product_id)                               AS sku_count,
    ROUND(
        100.0 * COUNT(product_id) / SUM(COUNT(product_id)) OVER (),
    1)                                              AS pct_of_catalog,
    ROUND(SUM(total_revenue), 2)                    AS tier_revenue,
    ROUND(
        100.0 * SUM(total_revenue) / SUM(SUM(total_revenue)) OVER (),
    1)                                              AS pct_of_revenue,
    ROUND(AVG(total_revenue), 2)                    AS avg_revenue_per_sku
FROM classified
GROUP BY abc_class
ORDER BY abc_class;


-- ============================================================
-- BONUS: TOP 20 CLASS-A SKUs (for stakeholder presentation)
-- ============================================================

SELECT
    product_id,
    COALESCE(category, 'uncategorized')             AS category,
    total_orders,
    total_revenue,
    cumulative_pct,
    'A'                                             AS abc_class
FROM classified
WHERE abc_class = 'A'
ORDER BY revenue_rank
LIMIT 20;


-- ============================================================
-- BONUS: CATEGORY-LEVEL ABC CONCENTRATION
-- Which product categories dominate Class A?
-- ============================================================

SELECT
    COALESCE(category, 'uncategorized')             AS category,
    abc_class,
    COUNT(product_id)                               AS sku_count,
    ROUND(SUM(total_revenue), 2)                    AS category_revenue,
    ROUND(AVG(total_revenue), 2)                    AS avg_sku_revenue
FROM classified
GROUP BY category, abc_class
ORDER BY category_revenue DESC
LIMIT 40;
