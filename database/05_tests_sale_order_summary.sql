-- =====================================================================
-- Test script for get_sale_order_summary (screenshot each result)
-- Parameters, in order:
--   start_date, end_date, gender, product_type, status, age_group,
--   group_by, sort_by, sort_dir
-- NULL = no filter.
-- group_by : none | product | product_type | customer | gender | age_group | month | status
-- sort_by  : order_date | total_amount | quantity | order_count | customer_name | label | status
-- =====================================================================

-- 1. Order lines from 1-10 Jan 2025, latest first
SELECT order_id, order_datetime, customer_name, gender, product_name, product_type,
       quantity, unit_price, total_amount, status
FROM get_sale_order_summary('2025-01-01', '2025-01-10', NULL, NULL, NULL, NULL, 'none', 'order_date', 'DESC');

-- 2. Combination: female customers, completed orders only, biggest line first
SELECT order_id, customer_name, product_name, total_amount, status
FROM get_sale_order_summary(NULL, NULL, 'F', NULL, 'COMPLETED', NULL, 'none', 'total_amount', 'DESC');

-- 3. Top-selling products by revenue
SELECT group_label AS product, order_count, total_quantity, total_revenue, revenue_share_pct
FROM get_sale_order_summary(NULL, NULL, NULL, NULL, 'COMPLETED', NULL, 'product', 'total_amount', 'DESC');

-- 4. Spending per age group, completed orders only
SELECT group_label AS age_group, customer_count, order_count, total_revenue, avg_order_value
FROM get_sale_order_summary(NULL, NULL, NULL, NULL, 'COMPLETED', NULL, 'age_group', 'label', 'ASC');

-- 5. Monthly sales trend for one product type
SELECT group_label AS month, order_count, total_quantity, total_revenue
FROM get_sale_order_summary(NULL, NULL, NULL, 'Sports Bottle', NULL, NULL, 'month', 'label', 'ASC');

-- 6. Male customers aged 25-34 ranked by total spending
SELECT group_label AS customer, order_count, total_revenue, avg_order_value
FROM get_sale_order_summary(NULL, NULL, 'M', NULL, NULL, '25-34', 'customer', 'total_amount', 'DESC');

-- 7. Members with the most orders
SELECT group_label AS customer, order_count, total_revenue
FROM get_sale_order_summary(NULL, NULL, NULL, NULL, NULL, NULL, 'customer', 'order_count', 'DESC');

-- 8. No matching data -> empty result, no error
SELECT * FROM get_sale_order_summary('2030-01-01', NULL, NULL, NULL, NULL, NULL, 'none', 'order_date', 'DESC');

-- 9. Expected errors (run one at a time)
SELECT * FROM get_sale_order_summary('2025-02-01', '2025-01-01', NULL, NULL, NULL, NULL, 'none', 'order_date', 'DESC'); -- start after end
SELECT * FROM get_sale_order_summary(NULL, NULL, 'X', NULL, NULL, NULL, 'none', 'order_date', 'DESC');                  -- bad gender
SELECT * FROM get_sale_order_summary(NULL, NULL, NULL, NULL, 'SHIPPED', NULL, 'none', 'order_date', 'DESC');            -- bad status
SELECT * FROM get_sale_order_summary(NULL, NULL, NULL, NULL, NULL, NULL, 'password', 'order_date', 'DESC');             -- not an allowed grouping
SELECT * FROM get_sale_order_summary(NULL, NULL, NULL, NULL, NULL, NULL, 'none', 'id; DROP TABLE member;--', 'DESC');   -- rejected sort value
