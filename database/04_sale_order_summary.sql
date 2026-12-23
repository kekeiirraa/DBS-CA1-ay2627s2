-- =====================================================================
-- Admin dashboard: get_sale_order_summary
-- Run after 01 and 02
-- =====================================================================

-- get_age_group: turns a dob into an age group label
CREATE OR REPLACE FUNCTION public.get_age_group(p_dob DATE)
RETURNS VARCHAR
LANGUAGE plpgsql
AS $$
DECLARE
    v_age INTEGER;
BEGIN
    v_age := EXTRACT(YEAR FROM CURRENT_DATE) - EXTRACT(YEAR FROM p_dob);

    -- birthday not reached yet this year -> minus 1
    IF EXTRACT(MONTH FROM CURRENT_DATE) * 100 + EXTRACT(DAY FROM CURRENT_DATE)
       < EXTRACT(MONTH FROM p_dob) * 100 + EXTRACT(DAY FROM p_dob) THEN
        v_age := v_age - 1;
    END IF;

    IF v_age < 25 THEN
        RETURN 'Under 25';
    ELSIF v_age <= 34 THEN
        RETURN '25-34';
    ELSIF v_age <= 44 THEN
        RETURN '35-44';
    ELSE
        RETURN '45 and above';
    END IF;
END;
$$;


-- drop old version first (return columns changed)
DROP FUNCTION IF EXISTS public.get_sale_order_summary(DATE, DATE, CHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR);

-- get_sale_order_summary: filter + group + sort sales for the dashboard
-- NULL filter = no filter
-- group_by: none | product | product_type | customer | gender | age_group | month | status
-- sort_by : order_date | total_amount | quantity | order_count | customer_name | label | status
-- SELECT * FROM get_sale_order_summary('2025-01-01', '2025-01-10', NULL, NULL, NULL, NULL, 'none', 'order_date', 'DESC');
CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_start_date   DATE,
    p_end_date     DATE,
    p_gender       CHAR(1),
    p_product_type VARCHAR,
    p_status       VARCHAR,
    p_age_group    VARCHAR,
    p_group_by     VARCHAR,
    p_sort_by      VARCHAR,
    p_sort_dir     VARCHAR
)
RETURNS TABLE (
    group_label       TEXT,      -- grouped mode only
    order_id          INTEGER,   -- detail mode only (order_id to status)
    order_datetime    TIMESTAMP, -- grouped mode: latest order in the group
    customer_name     VARCHAR,
    gender            CHAR(1),
    age_group         VARCHAR,
    product_name      VARCHAR,
    product_type      VARCHAR,
    quantity          NUMERIC,
    unit_price        NUMERIC,
    total_amount      NUMERIC,
    status            VARCHAR,
    order_count       BIGINT,    -- grouped mode: totals per group
    customer_count    BIGINT,
    total_quantity    NUMERIC,
    total_revenue     NUMERIC,
    avg_order_value   NUMERIC,
    revenue_share_pct NUMERIC,
    overall_orders    BIGINT,    -- totals for ALL filtered rows (stat cards)
    overall_customers BIGINT,
    overall_revenue   NUMERIC,
    overall_avg_order NUMERIC
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_group           VARCHAR;
    v_sort            VARCHAR;
    v_dir             VARCHAR;
    v_total_orders    BIGINT;
    v_total_customers BIGINT;
    v_total_qty       NUMERIC;
    v_total_revenue   NUMERIC;
    v_avg_order_value NUMERIC;
BEGIN
    -- blank / NULL -> default values
    v_group := LOWER(COALESCE(TRIM(p_group_by), 'none'));
    IF v_group = '' THEN v_group := 'none'; END IF;

    v_sort := LOWER(COALESCE(TRIM(p_sort_by), 'order_date'));
    IF v_sort = '' THEN v_sort := 'order_date'; END IF;

    v_dir := UPPER(COALESCE(TRIM(p_sort_dir), 'DESC'));
    IF v_dir = '' THEN v_dir := 'DESC'; END IF;

    -- check inputs against fixed lists
    IF p_start_date IS NOT NULL AND p_end_date IS NOT NULL AND p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date cannot be after end date.';
    END IF;
    IF p_gender IS NOT NULL AND UPPER(p_gender) NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Gender must be M or F.';
    END IF;
    IF p_status IS NOT NULL AND UPPER(p_status) NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Status must be COMPLETED, PACKING or CANCELLED.';
    END IF;
    IF p_age_group IS NOT NULL AND p_age_group NOT IN ('Under 25', '25-34', '35-44', '45 and above') THEN
        RAISE EXCEPTION 'Unknown age group "%".', p_age_group;
    END IF;
    IF v_group NOT IN ('none', 'product', 'product_type', 'customer', 'gender', 'age_group', 'month', 'status') THEN
        RAISE EXCEPTION 'Cannot group by "%".', p_group_by;
    END IF;
    IF v_sort NOT IN ('order_date', 'total_amount', 'quantity', 'order_count', 'customer_name', 'label', 'status') THEN
        RAISE EXCEPTION 'Cannot sort by "%".', p_sort_by;
    END IF;
    IF v_dir NOT IN ('ASC', 'DESC') THEN
        RAISE EXCEPTION 'Sort direction must be ASC or DESC.';
    END IF;

    -- overall totals for the filtered data (stat cards)
    SELECT COUNT(DISTINCT so.id),
           COUNT(DISTINCT m.id),
           COALESCE(SUM(soi.quantity), 0),
           COALESCE(SUM(soi.quantity * p.unit_price), 0)
    INTO v_total_orders, v_total_customers, v_total_qty, v_total_revenue
    FROM public.sale_order so
    JOIN public.member m            ON m.id = so.member_id
    JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
    JOIN public.product p           ON p.id = soi.product_id
    WHERE (p_start_date   IS NULL OR CAST(so.order_datetime AS DATE) >= p_start_date)
      AND (p_end_date     IS NULL OR CAST(so.order_datetime AS DATE) <= p_end_date)
      AND (p_gender       IS NULL OR m.gender = UPPER(p_gender))
      AND (p_product_type IS NULL OR p.product_type = p_product_type)
      AND (p_status       IS NULL OR so.status = UPPER(p_status))
      AND (p_age_group    IS NULL OR public.get_age_group(m.dob) = p_age_group);

    -- avoid dividing by 0
    IF v_total_orders > 0 THEN
        v_avg_order_value := ROUND(v_total_revenue / v_total_orders, 2);
    ELSE
        v_avg_order_value := 0;
    END IF;

    -- -----------------------------------------------------------------
    -- DETAIL MODE (no grouping): one row per order item
    -- inner query adds 2 sort columns using CASE:
    --   sort_num  -> for number sorts (amount, quantity)
    --   sort_text -> for text sorts (date as text, name, status)
    -- -----------------------------------------------------------------
    IF v_group = 'none' THEN
        IF v_dir = 'ASC' THEN
            RETURN QUERY
            SELECT CAST(NULL AS TEXT), d.ord_id, d.ord_time, d.username, d.gender,
                   d.age_grp, d.prod_name, d.prod_type, d.qty, d.price, d.line_total, d.ord_status,
                   v_total_orders, v_total_customers, v_total_qty, v_total_revenue, v_avg_order_value,
                   d.share_pct,
                   v_total_orders, v_total_customers, v_total_revenue, v_avg_order_value
            FROM (
                SELECT so.id AS ord_id, so.order_datetime AS ord_time, m.username, m.gender,
                       public.get_age_group(m.dob) AS age_grp,
                       p.name AS prod_name, p.product_type AS prod_type,
                       soi.quantity AS qty, p.unit_price AS price,
                       soi.quantity * p.unit_price AS line_total,
                       so.status AS ord_status,
                       CASE WHEN v_total_revenue > 0
                            THEN ROUND(100 * (soi.quantity * p.unit_price) / v_total_revenue, 2)
                            ELSE 0 END AS share_pct,
                       CASE v_sort
                           WHEN 'total_amount' THEN soi.quantity * p.unit_price
                           WHEN 'order_count'  THEN soi.quantity * p.unit_price
                           WHEN 'quantity'     THEN soi.quantity
                           ELSE NULL END AS sort_num,
                       CASE v_sort
                           WHEN 'order_date'    THEN CAST(so.order_datetime AS VARCHAR)
                           WHEN 'customer_name' THEN m.username
                           WHEN 'label'         THEN m.username
                           WHEN 'status'        THEN so.status
                           ELSE NULL END AS sort_text
                FROM public.sale_order so
                JOIN public.member m            ON m.id = so.member_id
                JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
                JOIN public.product p           ON p.id = soi.product_id
                WHERE (p_start_date   IS NULL OR CAST(so.order_datetime AS DATE) >= p_start_date)
                  AND (p_end_date     IS NULL OR CAST(so.order_datetime AS DATE) <= p_end_date)
                  AND (p_gender       IS NULL OR m.gender = UPPER(p_gender))
                  AND (p_product_type IS NULL OR p.product_type = p_product_type)
                  AND (p_status       IS NULL OR so.status = UPPER(p_status))
                  AND (p_age_group    IS NULL OR public.get_age_group(m.dob) = p_age_group)
            ) AS d
            ORDER BY d.sort_num ASC, d.sort_text ASC, d.ord_id DESC, d.prod_name ASC;
        ELSE
            -- same query, DESC order
            RETURN QUERY
            SELECT CAST(NULL AS TEXT), d.ord_id, d.ord_time, d.username, d.gender,
                   d.age_grp, d.prod_name, d.prod_type, d.qty, d.price, d.line_total, d.ord_status,
                   v_total_orders, v_total_customers, v_total_qty, v_total_revenue, v_avg_order_value,
                   d.share_pct,
                   v_total_orders, v_total_customers, v_total_revenue, v_avg_order_value
            FROM (
                SELECT so.id AS ord_id, so.order_datetime AS ord_time, m.username, m.gender,
                       public.get_age_group(m.dob) AS age_grp,
                       p.name AS prod_name, p.product_type AS prod_type,
                       soi.quantity AS qty, p.unit_price AS price,
                       soi.quantity * p.unit_price AS line_total,
                       so.status AS ord_status,
                       CASE WHEN v_total_revenue > 0
                            THEN ROUND(100 * (soi.quantity * p.unit_price) / v_total_revenue, 2)
                            ELSE 0 END AS share_pct,
                       CASE v_sort
                           WHEN 'total_amount' THEN soi.quantity * p.unit_price
                           WHEN 'order_count'  THEN soi.quantity * p.unit_price
                           WHEN 'quantity'     THEN soi.quantity
                           ELSE NULL END AS sort_num,
                       CASE v_sort
                           WHEN 'order_date'    THEN CAST(so.order_datetime AS VARCHAR)
                           WHEN 'customer_name' THEN m.username
                           WHEN 'label'         THEN m.username
                           WHEN 'status'        THEN so.status
                           ELSE NULL END AS sort_text
                FROM public.sale_order so
                JOIN public.member m            ON m.id = so.member_id
                JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
                JOIN public.product p           ON p.id = soi.product_id
                WHERE (p_start_date   IS NULL OR CAST(so.order_datetime AS DATE) >= p_start_date)
                  AND (p_end_date     IS NULL OR CAST(so.order_datetime AS DATE) <= p_end_date)
                  AND (p_gender       IS NULL OR m.gender = UPPER(p_gender))
                  AND (p_product_type IS NULL OR p.product_type = p_product_type)
                  AND (p_status       IS NULL OR so.status = UPPER(p_status))
                  AND (p_age_group    IS NULL OR public.get_age_group(m.dob) = p_age_group)
            ) AS d
            ORDER BY d.sort_num DESC, d.sort_text DESC, d.ord_id DESC, d.prod_name ASC;
        END IF;
        RETURN;
    END IF;

    -- -----------------------------------------------------------------
    -- GROUPED MODE
    -- t = one row per order item + its group label (subquery in FROM)
    -- g = GROUP BY the label, aggregate, and add the 2 sort columns
    -- -----------------------------------------------------------------
    IF v_dir = 'ASC' THEN
        RETURN QUERY
        SELECT g.grp_label,
               CAST(NULL AS INTEGER), g.last_order,
               CAST(NULL AS VARCHAR), CAST(NULL AS CHAR(1)), CAST(NULL AS VARCHAR),
               CAST(NULL AS VARCHAR), CAST(NULL AS VARCHAR), CAST(NULL AS NUMERIC),
               CAST(NULL AS NUMERIC), CAST(NULL AS NUMERIC), CAST(NULL AS VARCHAR),
               g.ord_count, g.cust_count, g.qty_sum, g.rev_sum,
               ROUND(g.rev_sum / g.ord_count, 2),
               CASE WHEN v_total_revenue > 0
                    THEN ROUND(100 * g.rev_sum / v_total_revenue, 2)
                    ELSE 0 END,
               v_total_orders, v_total_customers, v_total_revenue, v_avg_order_value
        FROM (
            SELECT t.grp_label,
                   MAX(t.ord_time)          AS last_order,
                   COUNT(DISTINCT t.ord_id) AS ord_count,
                   COUNT(DISTINCT t.mem_id) AS cust_count,
                   SUM(t.qty)               AS qty_sum,
                   SUM(t.line_total)        AS rev_sum,
                   CASE v_sort
                       WHEN 'total_amount' THEN SUM(t.line_total)
                       WHEN 'quantity'     THEN SUM(t.qty)
                       WHEN 'order_count'  THEN COUNT(DISTINCT t.ord_id)
                       ELSE NULL END AS sort_num,
                   CASE v_sort
                       WHEN 'order_date' THEN CAST(MAX(t.ord_time) AS VARCHAR)
                       ELSE CAST(t.grp_label AS VARCHAR) END AS sort_text
            FROM (
                SELECT CAST(
                           CASE v_group
                               WHEN 'product'      THEN p.name
                               WHEN 'product_type' THEN COALESCE(p.product_type, 'Uncategorised')
                               WHEN 'customer'     THEN m.username
                               WHEN 'gender'       THEN CASE m.gender WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE 'Other' END
                               WHEN 'age_group'    THEN public.get_age_group(m.dob)
                               WHEN 'month'        THEN SUBSTRING(CAST(DATE_TRUNC('month', so.order_datetime) AS VARCHAR), 1, 7)
                               WHEN 'status'       THEN so.status
                           END AS TEXT) AS grp_label,
                       so.id                       AS ord_id,
                       m.id                        AS mem_id,
                       so.order_datetime           AS ord_time,
                       soi.quantity                AS qty,
                       soi.quantity * p.unit_price AS line_total
                FROM public.sale_order so
                JOIN public.member m            ON m.id = so.member_id
                JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
                JOIN public.product p           ON p.id = soi.product_id
                WHERE (p_start_date   IS NULL OR CAST(so.order_datetime AS DATE) >= p_start_date)
                  AND (p_end_date     IS NULL OR CAST(so.order_datetime AS DATE) <= p_end_date)
                  AND (p_gender       IS NULL OR m.gender = UPPER(p_gender))
                  AND (p_product_type IS NULL OR p.product_type = p_product_type)
                  AND (p_status       IS NULL OR so.status = UPPER(p_status))
                  AND (p_age_group    IS NULL OR public.get_age_group(m.dob) = p_age_group)
            ) AS t
            GROUP BY t.grp_label
        ) AS g
        ORDER BY g.sort_num ASC, g.sort_text ASC;
    ELSE
        -- same query, DESC order
        RETURN QUERY
        SELECT g.grp_label,
               CAST(NULL AS INTEGER), g.last_order,
               CAST(NULL AS VARCHAR), CAST(NULL AS CHAR(1)), CAST(NULL AS VARCHAR),
               CAST(NULL AS VARCHAR), CAST(NULL AS VARCHAR), CAST(NULL AS NUMERIC),
               CAST(NULL AS NUMERIC), CAST(NULL AS NUMERIC), CAST(NULL AS VARCHAR),
               g.ord_count, g.cust_count, g.qty_sum, g.rev_sum,
               ROUND(g.rev_sum / g.ord_count, 2),
               CASE WHEN v_total_revenue > 0
                    THEN ROUND(100 * g.rev_sum / v_total_revenue, 2)
                    ELSE 0 END,
               v_total_orders, v_total_customers, v_total_revenue, v_avg_order_value
        FROM (
            SELECT t.grp_label,
                   MAX(t.ord_time)          AS last_order,
                   COUNT(DISTINCT t.ord_id) AS ord_count,
                   COUNT(DISTINCT t.mem_id) AS cust_count,
                   SUM(t.qty)               AS qty_sum,
                   SUM(t.line_total)        AS rev_sum,
                   CASE v_sort
                       WHEN 'total_amount' THEN SUM(t.line_total)
                       WHEN 'quantity'     THEN SUM(t.qty)
                       WHEN 'order_count'  THEN COUNT(DISTINCT t.ord_id)
                       ELSE NULL END AS sort_num,
                   CASE v_sort
                       WHEN 'order_date' THEN CAST(MAX(t.ord_time) AS VARCHAR)
                       ELSE CAST(t.grp_label AS VARCHAR) END AS sort_text
            FROM (
                SELECT CAST(
                           CASE v_group
                               WHEN 'product'      THEN p.name
                               WHEN 'product_type' THEN COALESCE(p.product_type, 'Uncategorised')
                               WHEN 'customer'     THEN m.username
                               WHEN 'gender'       THEN CASE m.gender WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE 'Other' END
                               WHEN 'age_group'    THEN public.get_age_group(m.dob)
                               WHEN 'month'        THEN SUBSTRING(CAST(DATE_TRUNC('month', so.order_datetime) AS VARCHAR), 1, 7)
                               WHEN 'status'       THEN so.status
                           END AS TEXT) AS grp_label,
                       so.id                       AS ord_id,
                       m.id                        AS mem_id,
                       so.order_datetime           AS ord_time,
                       soi.quantity                AS qty,
                       soi.quantity * p.unit_price AS line_total
                FROM public.sale_order so
                JOIN public.member m            ON m.id = so.member_id
                JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
                JOIN public.product p           ON p.id = soi.product_id
                WHERE (p_start_date   IS NULL OR CAST(so.order_datetime AS DATE) >= p_start_date)
                  AND (p_end_date     IS NULL OR CAST(so.order_datetime AS DATE) <= p_end_date)
                  AND (p_gender       IS NULL OR m.gender = UPPER(p_gender))
                  AND (p_product_type IS NULL OR p.product_type = p_product_type)
                  AND (p_status       IS NULL OR so.status = UPPER(p_status))
                  AND (p_age_group    IS NULL OR public.get_age_group(m.dob) = p_age_group)
            ) AS t
            GROUP BY t.grp_label
        ) AS g
        ORDER BY g.sort_num DESC, g.sort_text DESC;
    END IF;
END;
$$;