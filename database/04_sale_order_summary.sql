-- =====================================================================
-- ST0525 DBS CA1 - Admin dashboard: get_sale_order_summary
--
-- One function that supports every combination of:
--   FILTER : date range, gender, product type, order status, age group
--   GROUP  : none (line detail) | product | product_type | customer |
--            gender | age_group | month | status
--   SORT   : order_date | total_amount | quantity | order_count |
--            customer_name | label | status   +  ASC/DESC
--
-- Detail mode (p_group_by = 'none') returns one row per order line.
-- The overall KPI totals are repeated on every row (from a totals CTE),
-- so the stat cards also come from the database.
-- Grouped mode returns one row per group with its aggregates and its
-- share of total revenue.
--
-- Static SQL with CASE expressions (no dynamic EXECUTE), so the
-- function cannot be hit by SQL injection.
-- =====================================================================

DROP FUNCTION IF EXISTS public.get_sale_order_summary(DATE, DATE, CHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR);

CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_start_date   DATE    DEFAULT NULL,
    p_end_date     DATE    DEFAULT NULL,
    p_gender       CHAR(1) DEFAULT NULL,   -- 'M' / 'F'
    p_product_type VARCHAR DEFAULT NULL,   -- e.g. 'Sports Bottle'
    p_status       VARCHAR DEFAULT NULL,   -- COMPLETED / PACKING / CANCELLED
    p_age_group    VARCHAR DEFAULT NULL,   -- 'Under 25' / '25-34' / '35-44' / '45 and above'
    p_group_by     VARCHAR DEFAULT 'none',
    p_sort_by      VARCHAR DEFAULT 'order_date',
    p_sort_dir     VARCHAR DEFAULT 'DESC'
)
RETURNS TABLE (
    group_label      TEXT,        -- NULL in detail mode
    order_id         INTEGER,     -- detail-only columns (NULL when grouped)
    order_datetime   TIMESTAMP,
    customer_name    VARCHAR,
    gender           CHAR(1),
    age_group        TEXT,
    product_name     VARCHAR,
    product_type     VARCHAR,
    quantity         NUMERIC,
    unit_price       NUMERIC,
    total_amount     NUMERIC,
    status           VARCHAR,
    order_count      BIGINT,      -- aggregates: per group, or overall totals in detail mode
    customer_count   BIGINT,
    total_quantity   NUMERIC,
    total_revenue    NUMERIC,
    avg_order_value  NUMERIC,
    revenue_share_pct NUMERIC
)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    v_group TEXT := lower(COALESCE(NULLIF(btrim(p_group_by), ''), 'none'));
    v_sort  TEXT := lower(COALESCE(NULLIF(btrim(p_sort_by),  ''), 'order_date'));
    v_desc  BOOLEAN := upper(COALESCE(p_sort_dir, 'DESC')) = 'DESC';
BEGIN
    -- ---------------- validation ----------------
    IF p_start_date IS NOT NULL AND p_end_date IS NOT NULL AND p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date cannot be after end date.' USING ERRCODE = '22023';
    END IF;
    IF p_gender IS NOT NULL AND upper(p_gender) NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Gender must be M or F.' USING ERRCODE = '22023';
    END IF;
    IF p_status IS NOT NULL AND upper(p_status) NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Status must be COMPLETED, PACKING or CANCELLED.' USING ERRCODE = '22023';
    END IF;
    IF p_age_group IS NOT NULL AND p_age_group NOT IN ('Under 25', '25-34', '35-44', '45 and above') THEN
        RAISE EXCEPTION 'Unknown age group "%".', p_age_group USING ERRCODE = '22023';
    END IF;
    IF v_group NOT IN ('none', 'product', 'product_type', 'customer', 'gender', 'age_group', 'month', 'status') THEN
        RAISE EXCEPTION 'Cannot group by "%".', p_group_by USING ERRCODE = '22023';
    END IF;
    IF v_sort NOT IN ('order_date', 'total_amount', 'quantity', 'order_count', 'customer_name', 'label', 'status') THEN
        RAISE EXCEPTION 'Cannot sort by "%".', p_sort_by USING ERRCODE = '22023';
    END IF;
    IF upper(COALESCE(p_sort_dir, 'DESC')) NOT IN ('ASC', 'DESC') THEN
        RAISE EXCEPTION 'Sort direction must be ASC or DESC.' USING ERRCODE = '22023';
    END IF;

    -- ---------------- detail mode ----------------
    IF v_group = 'none' THEN
        RETURN QUERY
        WITH lines AS (
            SELECT so.id AS o_id, so.order_datetime AS o_dt, m.id AS m_id, m.username, m.gender AS g,
                   CASE WHEN date_part('year', age(m.dob)) < 25 THEN 'Under 25'
                        WHEN date_part('year', age(m.dob)) < 35 THEN '25-34'
                        WHEN date_part('year', age(m.dob)) < 45 THEN '35-44'
                        ELSE '45 and above' END AS ag,
                   p.name AS p_name, p.product_type AS p_type, soi.quantity AS qty, p.unit_price AS price,
                   soi.quantity * p.unit_price AS line_total, so.status AS st
            FROM public.sale_order so
            JOIN public.member m            ON m.id = so.member_id
            JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
            JOIN public.product p           ON p.id = soi.product_id
            WHERE (p_start_date   IS NULL OR so.order_datetime >= p_start_date)
              AND (p_end_date     IS NULL OR so.order_datetime <  p_end_date + 1)   -- end date inclusive
              AND (p_gender       IS NULL OR m.gender = upper(p_gender))
              AND (p_product_type IS NULL OR p.product_type = p_product_type)
              AND (p_status       IS NULL OR so.status = upper(p_status))
        ),
        filtered AS (
            SELECT * FROM lines WHERE p_age_group IS NULL OR lines.ag = p_age_group
        ),
        totals AS (   -- KPI figures for the stat cards
            SELECT COUNT(DISTINCT f.o_id) AS n_orders, COUNT(DISTINCT f.m_id) AS n_customers,
                   SUM(f.qty) AS qty, SUM(f.line_total) AS revenue
            FROM filtered f
        )
        SELECT NULL::TEXT, l.o_id, l.o_dt, l.username, l.g, l.ag, l.p_name, l.p_type,
               l.qty, l.price, l.line_total, l.st,
               t.n_orders, t.n_customers, t.qty, t.revenue,
               ROUND(t.revenue / NULLIF(t.n_orders, 0), 2),
               ROUND(100 * l.line_total / NULLIF(t.revenue, 0), 2)
        FROM filtered l
        CROSS JOIN totals t
        ORDER BY
            CASE WHEN v_sort = 'order_date'    AND v_desc     THEN l.o_dt END DESC,
            CASE WHEN v_sort = 'order_date'    AND NOT v_desc THEN l.o_dt END ASC,
            CASE WHEN v_sort IN ('total_amount','order_count') AND v_desc     THEN l.line_total END DESC,
            CASE WHEN v_sort IN ('total_amount','order_count') AND NOT v_desc THEN l.line_total END ASC,
            CASE WHEN v_sort = 'quantity'      AND v_desc     THEN l.qty END DESC,
            CASE WHEN v_sort = 'quantity'      AND NOT v_desc THEN l.qty END ASC,
            CASE WHEN v_sort IN ('customer_name','label') AND v_desc     THEN l.username END DESC,
            CASE WHEN v_sort IN ('customer_name','label') AND NOT v_desc THEN l.username END ASC,
            CASE WHEN v_sort = 'status'        AND v_desc     THEN l.st END DESC,
            CASE WHEN v_sort = 'status'        AND NOT v_desc THEN l.st END ASC,
            l.o_id DESC, l.p_name;
        RETURN;
    END IF;

    -- ---------------- grouped mode ----------------
    RETURN QUERY
    WITH lines AS (
        SELECT so.id AS o_id, so.order_datetime AS o_dt, m.id AS m_id, m.username, m.gender AS g,
               CASE WHEN date_part('year', age(m.dob)) < 25 THEN 'Under 25'
                    WHEN date_part('year', age(m.dob)) < 35 THEN '25-34'
                    WHEN date_part('year', age(m.dob)) < 45 THEN '35-44'
                    ELSE '45 and above' END AS ag,
               p.name AS p_name, p.product_type AS p_type, soi.quantity AS qty,
               soi.quantity * p.unit_price AS line_total, so.status AS st
        FROM public.sale_order so
        JOIN public.member m            ON m.id = so.member_id
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        JOIN public.product p           ON p.id = soi.product_id
        WHERE (p_start_date   IS NULL OR so.order_datetime >= p_start_date)
          AND (p_end_date     IS NULL OR so.order_datetime <  p_end_date + 1)
          AND (p_gender       IS NULL OR m.gender = upper(p_gender))
          AND (p_product_type IS NULL OR p.product_type = p_product_type)
          AND (p_status       IS NULL OR so.status = upper(p_status))
    ),
    keyed AS (
        SELECT l.*,
               CASE v_group
                   WHEN 'product'      THEN l.p_name::TEXT
                   WHEN 'product_type' THEN COALESCE(l.p_type, 'Uncategorised')::TEXT
                   WHEN 'customer'     THEN l.username::TEXT
                   WHEN 'gender'       THEN CASE l.g WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE 'Other' END
                   WHEN 'age_group'    THEN l.ag
                   WHEN 'month'        THEN to_char(l.o_dt, 'YYYY-MM')
                   WHEN 'status'       THEN l.st::TEXT
               END AS grp
        FROM lines l
        WHERE p_age_group IS NULL OR l.ag = p_age_group
    ),
    agg AS (
        SELECT k.grp,
               COUNT(DISTINCT k.o_id) AS n_orders,
               COUNT(DISTINCT k.m_id) AS n_customers,
               SUM(k.qty)             AS qty,
               SUM(k.line_total)      AS revenue,
               MAX(k.o_dt)            AS last_order
        FROM keyed k
        GROUP BY k.grp
    )
    SELECT a.grp, NULL::INTEGER, a.last_order, NULL::VARCHAR, NULL::CHAR(1), NULL::TEXT,
           NULL::VARCHAR, NULL::VARCHAR, NULL::NUMERIC, NULL::NUMERIC, NULL::NUMERIC, NULL::VARCHAR,
           a.n_orders, a.n_customers, a.qty, a.revenue,
           ROUND(a.revenue / NULLIF(a.n_orders, 0), 2),
           ROUND(100 * a.revenue / NULLIF(SUM(a.revenue) OVER (), 0), 2)
    FROM agg a
    ORDER BY
        CASE WHEN v_sort = 'order_date'   AND v_desc     THEN a.last_order END DESC,
        CASE WHEN v_sort = 'order_date'   AND NOT v_desc THEN a.last_order END ASC,
        CASE WHEN v_sort = 'total_amount' AND v_desc     THEN a.revenue END DESC,
        CASE WHEN v_sort = 'total_amount' AND NOT v_desc THEN a.revenue END ASC,
        CASE WHEN v_sort = 'quantity'     AND v_desc     THEN a.qty END DESC,
        CASE WHEN v_sort = 'quantity'     AND NOT v_desc THEN a.qty END ASC,
        CASE WHEN v_sort = 'order_count'  AND v_desc     THEN a.n_orders END DESC,
        CASE WHEN v_sort = 'order_count'  AND NOT v_desc THEN a.n_orders END ASC,
        CASE WHEN v_sort IN ('label','customer_name','status') AND v_desc     THEN a.grp END DESC,
        CASE WHEN v_sort IN ('label','customer_name','status') AND NOT v_desc THEN a.grp END ASC,
        a.revenue DESC, a.grp;
END;
$$;
