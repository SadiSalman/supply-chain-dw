/*
===============================================================================
Script    : scripts/gold/ddl_gold.sql
Purpose   : Business-ready STAR SCHEMA exposed as views over the silver layer,
            built for the delivery / profitability / fraud questions in
            docs/01_business_requirements.md.
Grain     : gold.fact_order_items -> ONE ROW PER ORDER LINE ITEM (order_item_id)
Params    : none
Depends on: silver.load_silver has run (silver.order_items populated)
Idempotent: YES (CREATE OR ALTER VIEW). No data is stored in gold.

Star schema
  gold.fact_order_items  (grain: order line item)
     |-- customer_key     -> gold.dim_customers     (1:N)
     |-- product_key      -> gold.dim_products      (1:N)
     |-- geography_key    -> gold.dim_geography     (1:N)  order destination
     |-- shipping_key     -> gold.dim_shipping      (1:N)  mode x delivery status
     |-- order_status_key -> gold.dim_order_status  (1:N)  status x payment type
     |-- order_date_key   -> gold.dim_date          (1:N)  role-playing: ORDER date
     '-- ship_date_key    -> gold.dim_date          (1:N)  role-playing: SHIP date

Surrogate keys
  * dim_customers.customer_key = source customer_id,
    dim_products.product_key   = source product_card_id (stable natural keys).
  * dim_geography / dim_shipping / dim_order_status keys are generated with a
    deterministic window function over the SAME ORDER BY in the dimension and
    in the fact, so they always agree. Because they are view-generated, keys
    may renumber if NEW combinations appear in a later load: always reload the
    whole model (Power BI refresh) rather than caching keys elsewhere.
  * date keys are yyyymmdd integers.
===============================================================================
*/
USE SupplyChainDW;
GO

-------------------------------------------------------------------------------
-- DIM: customers (PII-safe; one row per customer_id)
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_customers
AS
SELECT  customer_id          AS customer_key,
        customer_id,
        customer_first_name,
        customer_last_initial,
        customer_email_hash,
        customer_segment,
        customer_city,
        customer_state,
        customer_country
FROM
(
    SELECT  s.*,
            ROW_NUMBER() OVER (PARTITION BY s.customer_id
                               ORDER BY s.order_datetime DESC, s.order_item_id DESC) AS rn
    FROM    silver.order_items AS s
    WHERE   s.customer_id IS NOT NULL
) AS x
WHERE x.rn = 1;      -- latest known attributes per customer
GO

-------------------------------------------------------------------------------
-- DIM: products (one row per product_card_id, latest attributes)
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_products
AS
SELECT  product_card_id      AS product_key,
        product_card_id,
        product_name,
        product_price        AS list_price,
        product_status,
        product_image,
        category_id,
        category_name,
        department_id,
        department_name
FROM
(
    SELECT  s.*,
            ROW_NUMBER() OVER (PARTITION BY s.product_card_id
                               ORDER BY s.order_datetime DESC, s.order_item_id DESC) AS rn
    FROM    silver.order_items AS s
    WHERE   s.product_card_id IS NOT NULL
) AS x
WHERE x.rn = 1;
GO

-------------------------------------------------------------------------------
-- DIM: geography (order destination: market > region > country > state > city)
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_geography
AS
SELECT  ROW_NUMBER() OVER (ORDER BY g.market, g.order_region, g.order_country,
                                    g.order_state, g.order_city)   AS geography_key,
        g.market,
        g.order_region   AS region,
        g.order_country  AS country,
        g.order_state    AS state,
        g.order_city     AS city
FROM
(
    SELECT DISTINCT market, order_region, order_country, order_state, order_city
    FROM   silver.order_items
) AS g;
GO

-------------------------------------------------------------------------------
-- DIM: shipping (shipping mode x delivery status)
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_shipping
AS
SELECT  ROW_NUMBER() OVER (ORDER BY h.shipping_mode, h.delivery_status) AS shipping_key,
        h.shipping_mode,
        h.delivery_status
FROM
(
    SELECT DISTINCT shipping_mode, delivery_status
    FROM   silver.order_items
) AS h;
GO

-------------------------------------------------------------------------------
-- DIM: order status (junk dimension: status x payment type + risk flags)
--      Added beyond the original brief so fraud / cancellation can be sliced.
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_order_status
AS
SELECT  ROW_NUMBER() OVER (ORDER BY o.order_status, o.payment_type) AS order_status_key,
        o.order_status,
        o.payment_type,
        CAST(CASE WHEN o.order_status = N'SUSPECTED_FRAUD' THEN 1 ELSE 0 END AS BIT) AS is_fraud_status,
        CAST(CASE WHEN o.order_status = N'CANCELED'        THEN 1 ELSE 0 END AS BIT) AS is_cancelled_status
FROM
(
    SELECT DISTINCT order_status, payment_type
    FROM   silver.order_items
) AS o;
GO

-------------------------------------------------------------------------------
-- DIM: date (calendar covering full years of order & ship dates)
--      Role-playing: relate once as ORDER date and once as SHIP date.
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.dim_date
AS
WITH bounds AS
(
    SELECT  DATEFROMPARTS(YEAR(MIN(order_date)), 1, 1)                          AS d0,
            DATEFROMPARTS(YEAR(MAX(COALESCE(shipping_date, order_date))), 12, 31) AS d1
    FROM    silver.order_items
),
nums AS
(
    SELECT TOP ((SELECT ISNULL(DATEDIFF(DAY, d0, d1) + 1, 0) FROM bounds))
           ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
    FROM   sys.all_objects AS a CROSS JOIN sys.all_objects AS b
),
cal AS
(
    SELECT DATEADD(DAY, n.i, b.d0) AS full_date
    FROM   nums AS n CROSS JOIN bounds AS b
)
SELECT  CONVERT(INT, CONVERT(CHAR(8), c.full_date, 112))                  AS date_key,
        c.full_date,
        YEAR(c.full_date)                                                 AS year_number,
        DATEPART(QUARTER, c.full_date)                                    AS quarter_number,
        CONCAT(N'Q', DATEPART(QUARTER, c.full_date))                      AS quarter_name,
        MONTH(c.full_date)                                                AS month_number,
        DATENAME(MONTH, c.full_date)                                      AS month_name,
        LEFT(DATENAME(MONTH, c.full_date), 3)                             AS month_short,
        CONVERT(CHAR(7), c.full_date, 126)                                AS year_month,          -- 2017-03
        DATEPART(ISO_WEEK, c.full_date)                                   AS iso_week_number,
        DAY(c.full_date)                                                  AS day_of_month,
        (DATEDIFF(DAY, '19000101', c.full_date) % 7) + 1                  AS day_of_week_number,  -- Mon=1 (1900-01-01 was a Monday)
        DATENAME(WEEKDAY, c.full_date)                                    AS day_name,
        CAST(CASE WHEN (DATEDIFF(DAY, '19000101', c.full_date) % 7) + 1 IN (6, 7)
                  THEN 1 ELSE 0 END AS BIT)                               AS is_weekend,
        EOMONTH(c.full_date)                                              AS month_end_date
FROM    cal AS c;
GO

-------------------------------------------------------------------------------
-- FACT: order items (grain = one row per order line item)
-------------------------------------------------------------------------------
CREATE OR ALTER VIEW gold.fact_order_items
AS
SELECT
    -- degenerate dimensions
    s.order_item_id,
    s.order_id,

    -- foreign keys
    s.customer_id                                                              AS customer_key,
    s.product_card_id                                                          AS product_key,
    DENSE_RANK() OVER (ORDER BY s.market, s.order_region, s.order_country,
                                s.order_state, s.order_city)                   AS geography_key,
    DENSE_RANK() OVER (ORDER BY s.shipping_mode, s.delivery_status)            AS shipping_key,
    DENSE_RANK() OVER (ORDER BY s.order_status, s.payment_type)                AS order_status_key,
    CONVERT(INT, CONVERT(CHAR(8), s.order_date, 112))                          AS order_date_key,
    CASE WHEN s.shipping_date IS NULL THEN NULL
         ELSE CONVERT(INT, CONVERT(CHAR(8), s.shipping_date, 112)) END         AS ship_date_key,

    -- quantity & money
    s.order_item_quantity                                                      AS quantity,
    s.order_item_product_price                                                 AS unit_price,
    s.sales                                                                    AS gross_sales,
    s.order_item_discount                                                      AS discount_amount,
    s.order_item_discount_rate                                                 AS discount_rate,
    s.order_item_total                                                         AS net_sales,
    s.order_profit_per_order                                                   AS profit_amount,
    s.order_item_profit_ratio                                                  AS profit_ratio,

    -- shipping performance
    s.days_for_shipment_scheduled                                              AS scheduled_shipping_days,
    s.days_for_shipping_real                                                   AS actual_shipping_days,
    s.shipping_variance_days,
    s.late_delivery_risk,

    -- risk / quality flags (0/1, additive)
    CAST(s.is_late_delivery   AS TINYINT)                                      AS is_late_delivery,
    CAST(s.is_fraud           AS TINYINT)                                      AS is_fraud,
    CAST(s.is_cancelled       AS TINYINT)                                      AS is_cancelled,
    CAST(s.is_negative_profit AS TINYINT)                                      AS is_negative_profit,
    CAST(s.is_discounted      AS TINYINT)                                      AS is_discounted
FROM silver.order_items AS s;
GO

PRINT 'Gold views created.';
GO

/*
===============================================================================
DATA QUALITY VALIDATION  (run after the three loads; every row must be PASS)
===============================================================================
*/
WITH checks AS
(
    -- 1) fact row count reconciles to silver
    SELECT N'fact rows = silver rows' AS check_name,
           CAST((SELECT COUNT_BIG(*) FROM silver.order_items) AS DECIMAL(20,2)) AS expected_value,
           CAST((SELECT COUNT_BIG(*) FROM gold.fact_order_items) AS DECIMAL(20,2)) AS actual_value
    UNION ALL
    -- 2) grain is unique
    SELECT N'fact grain unique (order_item_id)',
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items),
           (SELECT COUNT_BIG(DISTINCT order_item_id) FROM gold.fact_order_items)
    UNION ALL
    -- 3) zero orphan foreign keys
    SELECT N'orphans: customer_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_customers d ON d.customer_key = f.customer_key
            WHERE f.customer_key IS NOT NULL AND d.customer_key IS NULL)
    UNION ALL
    SELECT N'orphans: product_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_products d ON d.product_key = f.product_key
            WHERE f.product_key IS NOT NULL AND d.product_key IS NULL)
    UNION ALL
    SELECT N'orphans: geography_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_geography d ON d.geography_key = f.geography_key
            WHERE d.geography_key IS NULL)
    UNION ALL
    SELECT N'orphans: shipping_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_shipping d ON d.shipping_key = f.shipping_key
            WHERE d.shipping_key IS NULL)
    UNION ALL
    SELECT N'orphans: order_status_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_order_status d ON d.order_status_key = f.order_status_key
            WHERE d.order_status_key IS NULL)
    UNION ALL
    SELECT N'orphans: order_date_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_date d ON d.date_key = f.order_date_key
            WHERE d.date_key IS NULL)
    UNION ALL
    SELECT N'orphans: ship_date_key', 0,
           (SELECT COUNT_BIG(*) FROM gold.fact_order_items f
            LEFT JOIN gold.dim_date d ON d.date_key = f.ship_date_key
            WHERE f.ship_date_key IS NOT NULL AND d.date_key IS NULL)
    UNION ALL
    -- 4) dimension keys are unique
    SELECT N'dim_customers key unique', (SELECT COUNT_BIG(*) FROM gold.dim_customers),
           (SELECT COUNT_BIG(DISTINCT customer_key) FROM gold.dim_customers)
    UNION ALL
    SELECT N'dim_products key unique', (SELECT COUNT_BIG(*) FROM gold.dim_products),
           (SELECT COUNT_BIG(DISTINCT product_key) FROM gold.dim_products)
    UNION ALL
    SELECT N'dim_geography key unique', (SELECT COUNT_BIG(*) FROM gold.dim_geography),
           (SELECT COUNT_BIG(DISTINCT geography_key) FROM gold.dim_geography)
    UNION ALL
    SELECT N'dim_date key unique', (SELECT COUNT_BIG(*) FROM gold.dim_date),
           (SELECT COUNT_BIG(DISTINCT date_key) FROM gold.dim_date)
    UNION ALL
    -- 5) totals reconcile gold = silver
    SELECT N'gross_sales gold = silver',
           (SELECT ISNULL(SUM(sales), 0) FROM silver.order_items),
           (SELECT ISNULL(SUM(gross_sales), 0) FROM gold.fact_order_items)
    UNION ALL
    SELECT N'profit gold = silver',
           (SELECT ISNULL(SUM(order_profit_per_order), 0) FROM silver.order_items),
           (SELECT ISNULL(SUM(profit_amount), 0) FROM gold.fact_order_items)
    UNION ALL
    -- 6) totals reconcile bronze = silver + rejects
    SELECT N'gross_sales bronze = silver + rejects',
           (SELECT ISNULL(SUM(TRY_CAST(sales AS DECIMAL(18,2))), 0) FROM bronze.dataco_supply_chain),
           (SELECT ISNULL(SUM(sales), 0) FROM silver.order_items)
         + (SELECT ISNULL(SUM(TRY_CAST(b.sales AS DECIMAL(18,2))), 0)
            FROM bronze.dataco_supply_chain AS b
            JOIN silver.dq_rejects AS r ON r.bronze_row_id = b.dwh_row_id)
    UNION ALL
    SELECT N'row count bronze = silver + rejects',
           (SELECT COUNT_BIG(*) FROM bronze.dataco_supply_chain),
           (SELECT COUNT_BIG(*) FROM silver.order_items) + (SELECT COUNT_BIG(*) FROM silver.dq_rejects)
)
SELECT  check_name,
        expected_value,
        actual_value,
        CASE WHEN expected_value = actual_value THEN 'PASS' ELSE 'FAIL' END AS status
FROM    checks
ORDER BY CASE WHEN expected_value = actual_value THEN 1 ELSE 0 END, check_name;
GO
