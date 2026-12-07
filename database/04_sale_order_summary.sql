-- =====================================================================
-- ST0525 DBS CA1 - Admin dashboard: get_sale_order_summary
-- =====================================================================

-- Helper function: age group from date of birth
CREATE OR REPLACE FUNCTION public.get_age_group(p_dob DATE)
RETURNS VARCHAR
LANGUAGE plpgsql
AS $$
DECLARE
    v_age INTEGER;
BEGIN
    v_age := EXTRACT(YEAR FROM CURRENT_DATE) - EXTRACT(YEAR FROM p_dob);

    -- Birthday not reached yet this year -> one year younger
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


DROP FUNCTION IF EXISTS public.get_sale_order_summary(DATE, DATE, CHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR);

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
    group_label       TEXT,
    order_id          INTEGER,
    order_datetime    TIMESTAMP,
    customer_name     VARCHAR,
    gender            CHAR(1),
    age_group         VARCHAR,
    product_name      VARCHAR,
    product_type      VARCHAR,
    quantity          NUMERIC,
    unit_price        NUMERIC,
    total_amount      NUMERIC,
    status            VARCHAR,
    order_count       BIGINT,
    customer_count    BIGINT,
    total_quantity    NUMERIC,
    total_revenue     NUMERIC,
    avg_order_value   NUMERIC,
    revenue_share_pct NUMERIC,
    -- overall totals for all filtered data (same on every row)
    overall_orders    BIGINT,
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
    v_group := LOWER(COALESCE(TRIM(p_group_by), 'none'));
    IF v_group = '' THEN v_group := 'none'; END IF;

    v_sort := LOWER(COALESCE(TRIM(p_sort_by), 'order_date'));
    IF v_sort = '' THEN v_sort := 'order_date'; END IF;

    v_dir := UPPER(COALESCE(TRIM(p_sort_dir), 'DESC'));
    IF v_dir = '' THEN v_dir := 'DESC'; END IF;

    -- Input validation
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

    -- Overall KPI totals for the filtered data (used by the stat cards)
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

    IF v_total_orders > 0 THEN
        v_avg_order_value := ROUND(v_total_revenue / v_total_orders, 2);
    ELSE
        v_avg_order_value := 0;
    END IF;

    -- Detail mode (no grouping)
    IF v_group = 'none' THEN
        RETURN QUERY
        SELECT CAST(NULL AS TEXT),
               so.id,
               so.order_datetime,
               m.username,
               m.gender,
               public.get_age_group(m.dob),
               p.name,
               p.product_type,
               soi.quantity,
               p.unit_price,
               soi.quantity * p.unit_price,
               so.status,
               v_total_orders,
               v_total_customers,
               v_total_qty,
               v_total_revenue,
               v_avg_order_value,
               CASE WHEN v_total_revenue > 0
                    THEN ROUND(100 * (soi.quantity * p.unit_price) / v_total_revenue, 2)
                    ELSE 0 END,
               v_total_orders,
               v_total_customers,
               v_total_revenue,
               v_avg_order_value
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
        ORDER BY
            CASE WHEN v_sort = 'order_date'    AND v_dir = 'DESC' THEN so.order_datetime END DESC,
            CASE WHEN v_sort = 'order_date'    AND v_dir = 'ASC'  THEN so.order_datetime END ASC,
            CASE WHEN v_sort IN ('total_amount', 'order_count') AND v_dir = 'DESC' THEN (soi.quantity * p.unit_price) END DESC,
            CASE WHEN v_sort IN ('total_amount', 'order_count') AND v_dir = 'ASC'  THEN (soi.quantity * p.unit_price) END ASC,
            CASE WHEN v_sort = 'quantity'      AND v_dir = 'DESC' THEN soi.quantity END DESC,
            CASE WHEN v_sort = 'quantity'      AND v_dir = 'ASC'  THEN soi.quantity END ASC,
            CASE WHEN v_sort IN ('customer_name', 'label') AND v_dir = 'DESC' THEN m.username END DESC,
            CASE WHEN v_sort IN ('customer_name', 'label') AND v_dir = 'ASC'  THEN m.username END ASC,
            CASE WHEN v_sort = 'status'        AND v_dir = 'DESC' THEN so.status END DESC,
            CASE WHEN v_sort = 'status'        AND v_dir = 'ASC'  THEN so.status END ASC,
            so.id DESC, p.name ASC;
        RETURN;
    END IF;

    -- Grouped mode
    -- The inner query (a subquery in FROM) gives one row per order line
    -- with the label of the group it belongs to. The outer query groups
    -- by that label and aggregates.
    RETURN QUERY
    SELECT t.grp_label,
           CAST(NULL AS INTEGER),
           MAX(t.ord_time),
           CAST(NULL AS VARCHAR),
           CAST(NULL AS CHAR(1)),
           CAST(NULL AS VARCHAR),
           CAST(NULL AS VARCHAR),
           CAST(NULL AS VARCHAR),
           CAST(NULL AS NUMERIC),
           CAST(NULL AS NUMERIC),
           CAST(NULL AS NUMERIC),
           CAST(NULL AS VARCHAR),
           COUNT(DISTINCT t.ord_id),
           COUNT(DISTINCT t.mem_id),
           SUM(t.qty),
           SUM(t.line_total),
           ROUND(SUM(t.line_total) / COUNT(DISTINCT t.ord_id), 2),
           CASE WHEN v_total_revenue > 0
                THEN ROUND(100 * SUM(t.line_total) / v_total_revenue, 2)
                ELSE 0 END,
           v_total_orders,
           v_total_customers,
           v_total_revenue,
           v_avg_order_value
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
               so.id                     AS ord_id,
               m.id                      AS mem_id,
               so.order_datetime         AS ord_time,
               soi.quantity              AS qty,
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
    ORDER BY
        CASE WHEN v_sort = 'order_date'   AND v_dir = 'DESC' THEN MAX(t.ord_time) END DESC,
        CASE WHEN v_sort = 'order_date'   AND v_dir = 'ASC'  THEN MAX(t.ord_time) END ASC,
        CASE WHEN v_sort = 'total_amount' AND v_dir = 'DESC' THEN SUM(t.line_total) END DESC,
        CASE WHEN v_sort = 'total_amount' AND v_dir = 'ASC'  THEN SUM(t.line_total) END ASC,
        CASE WHEN v_sort = 'quantity'     AND v_dir = 'DESC' THEN SUM(t.qty) END DESC,
        CASE WHEN v_sort = 'quantity'     AND v_dir = 'ASC'  THEN SUM(t.qty) END ASC,
        CASE WHEN v_sort = 'order_count'  AND v_dir = 'DESC' THEN COUNT(DISTINCT t.ord_id) END DESC,
        CASE WHEN v_sort = 'order_count'  AND v_dir = 'ASC'  THEN COUNT(DISTINCT t.ord_id) END ASC,
        CASE WHEN v_sort IN ('label', 'customer_name', 'status') AND v_dir = 'DESC' THEN t.grp_label END DESC,
        CASE WHEN v_sort IN ('label', 'customer_name', 'status') AND v_dir = 'ASC'  THEN t.grp_label END ASC,
        SUM(t.line_total) DESC,
        t.grp_label ASC;
END;
$$;
