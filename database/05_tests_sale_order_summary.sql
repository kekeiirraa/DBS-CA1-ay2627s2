-- =====================================================================
-- Test script for get_sale_order_summary (screenshot each result)
-- =====================================================================

-- 1. Setup-guide example: 1-10 Jan 2025, line detail, latest first
SELECT order_id, order_datetime, customer_name, gender, product_name, product_type,
       quantity, unit_price, total_amount, status, order_count, total_revenue, avg_order_value
FROM get_sale_order_summary(p_start_date => '2025-01-01', p_end_date => '2025-01-10');

-- 2. Combination: female customers, completed orders only, biggest line first
SELECT order_id, customer_name, product_name, total_amount, status
FROM get_sale_order_summary(p_gender => 'F', p_status => 'COMPLETED', p_sort_by => 'total_amount');

-- 3. Top-selling products by revenue (group + aggregate + sort)
SELECT group_label AS product, order_count, total_quantity, total_revenue, revenue_share_pct
FROM get_sale_order_summary(p_group_by => 'product', p_sort_by => 'total_amount') LIMIT 5;

-- 4. Spending per age group, completed orders only
SELECT group_label AS age_group, customer_count, order_count, total_revenue, avg_order_value
FROM get_sale_order_summary(p_group_by => 'age_group', p_status => 'COMPLETED', p_sort_by => 'label', p_sort_dir => 'ASC');

-- 5. Monthly sales trend for one category
SELECT group_label AS month, order_count, total_quantity, total_revenue
FROM get_sale_order_summary(p_group_by => 'month', p_product_type => 'Sports Bottle', p_sort_by => 'label', p_sort_dir => 'ASC');

-- 6. Customers ranked by spend, aged 25-34, males
SELECT group_label AS customer, order_count, total_revenue, avg_order_value
FROM get_sale_order_summary(p_group_by => 'customer', p_age_group => '25-34', p_gender => 'M', p_sort_by => 'total_amount');

-- 7. No matching data -> empty result, no error
SELECT * FROM get_sale_order_summary(p_start_date => '2030-01-01');

-- 8. Expected errors (run one at a time)
SELECT * FROM get_sale_order_summary(p_start_date => '2025-02-01', p_end_date => '2025-01-01'); -- start after end
SELECT * FROM get_sale_order_summary(p_gender => 'X');                                          -- bad gender
SELECT * FROM get_sale_order_summary(p_group_by => 'password');                                 -- not whitelisted
SELECT * FROM get_sale_order_summary(p_sort_by => 'id; DROP TABLE member;--');                  -- injection attempt rejected
