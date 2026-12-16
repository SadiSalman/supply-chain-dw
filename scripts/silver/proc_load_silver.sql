/*
===============================================================================
Script    : scripts/silver/proc_load_silver.sql
Purpose   : Stored procedure silver.load_silver - full refresh of the silver
            layer from bronze: clean, type, de-duplicate, standardise, mask PII
            and derive operational flags.
Grain     : silver.order_items = one row per order line item (order_item_id).
Params    : none
Depends on: bronze.load_bronze has run; silver/ddl_silver.sql
Idempotent: YES (CREATE OR ALTER + TRUNCATE before every load).

Transformation rules
  1. Trim text, strip CR/LF, empty string -> NULL.
  2. Cast with TRY_CAST / TRY_CONVERT: bad values become NULL, never an error.
  3. Dates parsed with style 101 (M/D/YYYY H:mm).
  4. De-duplicate on order_item_id (keep the most recently loaded bronze row);
     others go to silver.dq_rejects with reason DUPLICATE_ORDER_ITEM_ID.
  5. Rows without a valid order_item_id / order_id / order date are rejected.
  6. Standardise categoricals: order_status & payment_type -> UPPER_SNAKE,
     'EE. UU.' -> 'United States', numeric junk in customer_state -> 'Unknown'.
  7. PII: password and street dropped, e-mail hashed (SHA-256), last name -> initial.
  8. Derived: shipping_variance_days = real - scheduled; is_late_delivery,
     is_fraud, is_cancelled, is_negative_profit, is_discounted,
     is_amount_consistent.
  9. Reconciliation: bronze rows must equal silver rows + rejected rows.
===============================================================================
*/
USE SupplyChainDW;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @run_id      UNIQUEIDENTIFIER = NEWID();
    DECLARE @batch_start DATETIME2(3)     = SYSDATETIME();
    DECLARE @step_start  DATETIME2(3);
    DECLARE @step        NVARCHAR(200);
    DECLARE @bronze_rows BIGINT, @silver_rows BIGINT, @reject_rows BIGINT;

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Loading SILVER layer';
        PRINT '================================================';

        INSERT audit.etl_log (run_id, layer, step_name, status)
        VALUES (@run_id, N'silver', N'load_silver', N'STARTED');

        SELECT @bronze_rows = COUNT_BIG(*) FROM bronze.dataco_supply_chain;
        IF @bronze_rows = 0
            THROW 50002, 'Bronze table is empty - run bronze.load_bronze first.', 1;

        -- ---- Step 1: truncate targets ------------------------------------------
        SET @step = N'truncate silver tables';
        TRUNCATE TABLE silver.order_items;
        TRUNCATE TABLE silver.dq_rejects;

        -- ---- Step 2: trim / null-normalise all text columns ---------------------
        SET @step = N'stage #clean';
        SET @step_start = SYSDATETIME();
        IF OBJECT_ID(N'tempdb..#clean') IS NOT NULL DROP TABLE #clean;

        SELECT
            b.dwh_row_id AS bronze_row_id,
            -- customer_email is hashed in the next step and never stored in clear text
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.payment_type, CHAR(13), N''), CHAR(10), N''))), N'')                AS payment_type,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.days_for_shipping_real, CHAR(13), N''), CHAR(10), N''))), N'')      AS days_for_shipping_real,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.days_for_shipment_scheduled, CHAR(13), N''), CHAR(10), N''))), N'') AS days_for_shipment_scheduled,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.benefit_per_order, CHAR(13), N''), CHAR(10), N''))), N'')           AS benefit_per_order,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.sales_per_customer, CHAR(13), N''), CHAR(10), N''))), N'')          AS sales_per_customer,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.delivery_status, CHAR(13), N''), CHAR(10), N''))), N'')             AS delivery_status,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.late_delivery_risk, CHAR(13), N''), CHAR(10), N''))), N'')          AS late_delivery_risk,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.category_id, CHAR(13), N''), CHAR(10), N''))), N'')                 AS category_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.category_name, CHAR(13), N''), CHAR(10), N''))), N'')               AS category_name,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_city, CHAR(13), N''), CHAR(10), N''))), N'')               AS customer_city,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_country, CHAR(13), N''), CHAR(10), N''))), N'')            AS customer_country,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_email, CHAR(13), N''), CHAR(10), N''))), N'')              AS customer_email,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_fname, CHAR(13), N''), CHAR(10), N''))), N'')              AS customer_fname,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_id, CHAR(13), N''), CHAR(10), N''))), N'')                 AS customer_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_lname, CHAR(13), N''), CHAR(10), N''))), N'')              AS customer_lname,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_segment, CHAR(13), N''), CHAR(10), N''))), N'')            AS customer_segment,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_state, CHAR(13), N''), CHAR(10), N''))), N'')              AS customer_state,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.customer_zipcode, CHAR(13), N''), CHAR(10), N''))), N'')            AS customer_zipcode,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.department_id, CHAR(13), N''), CHAR(10), N''))), N'')               AS department_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.department_name, CHAR(13), N''), CHAR(10), N''))), N'')             AS department_name,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.latitude, CHAR(13), N''), CHAR(10), N''))), N'')                    AS latitude,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.longitude, CHAR(13), N''), CHAR(10), N''))), N'')                   AS longitude,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.market, CHAR(13), N''), CHAR(10), N''))), N'')                      AS market,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_city, CHAR(13), N''), CHAR(10), N''))), N'')                  AS order_city,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_country, CHAR(13), N''), CHAR(10), N''))), N'')               AS order_country,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_customer_id, CHAR(13), N''), CHAR(10), N''))), N'')           AS order_customer_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_date, CHAR(13), N''), CHAR(10), N''))), N'')                  AS order_date,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_id, CHAR(13), N''), CHAR(10), N''))), N'')                    AS order_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_cardprod_id, CHAR(13), N''), CHAR(10), N''))), N'')      AS order_item_cardprod_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_discount, CHAR(13), N''), CHAR(10), N''))), N'')         AS order_item_discount,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_discount_rate, CHAR(13), N''), CHAR(10), N''))), N'')    AS order_item_discount_rate,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_id, CHAR(13), N''), CHAR(10), N''))), N'')               AS order_item_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_product_price, CHAR(13), N''), CHAR(10), N''))), N'')    AS order_item_product_price,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_profit_ratio, CHAR(13), N''), CHAR(10), N''))), N'')     AS order_item_profit_ratio,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_quantity, CHAR(13), N''), CHAR(10), N''))), N'')         AS order_item_quantity,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.sales, CHAR(13), N''), CHAR(10), N''))), N'')                       AS sales,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_item_total, CHAR(13), N''), CHAR(10), N''))), N'')            AS order_item_total,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_profit_per_order, CHAR(13), N''), CHAR(10), N''))), N'')      AS order_profit_per_order,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_region, CHAR(13), N''), CHAR(10), N''))), N'')                AS order_region,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_state, CHAR(13), N''), CHAR(10), N''))), N'')                 AS order_state,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.order_status, CHAR(13), N''), CHAR(10), N''))), N'')                AS order_status,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_card_id, CHAR(13), N''), CHAR(10), N''))), N'')             AS product_card_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_category_id, CHAR(13), N''), CHAR(10), N''))), N'')         AS product_category_id,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_image, CHAR(13), N''), CHAR(10), N''))), N'')               AS product_image,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_name, CHAR(13), N''), CHAR(10), N''))), N'')                AS product_name,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_price, CHAR(13), N''), CHAR(10), N''))), N'')               AS product_price,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.product_status, CHAR(13), N''), CHAR(10), N''))), N'')              AS product_status,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.shipping_date, CHAR(13), N''), CHAR(10), N''))), N'')               AS shipping_date,
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(b.shipping_mode, CHAR(13), N''), CHAR(10), N''))), N'')               AS shipping_mode
        INTO #clean
        FROM bronze.dataco_supply_chain AS b;

        -- ---- Step 3: type, standardise, derive ----------------------------------
        SET @step = N'stage #typed';
        IF OBJECT_ID(N'tempdb..#typed') IS NOT NULL DROP TABLE #typed;

        SELECT
            t.*,
            ROW_NUMBER() OVER (PARTITION BY t.order_item_id ORDER BY t.bronze_row_id DESC) AS rn
        INTO #typed
        FROM
        (
            SELECT
                c.bronze_row_id,
                TRY_CAST(c.order_item_id AS INT)                                   AS order_item_id,
                TRY_CAST(c.order_id AS INT)                                        AS order_id,
                TRY_CAST(c.customer_id AS INT)                                     AS customer_id,
                TRY_CAST(c.product_card_id AS INT)                                 AS product_card_id,

                TRY_CONVERT(DATETIME2(0), c.order_date, 101)                       AS order_datetime,
                TRY_CONVERT(DATETIME2(0), c.shipping_date, 101)                    AS shipping_datetime,

                c.customer_fname                                                   AS customer_first_name,
                CASE WHEN c.customer_lname IS NULL THEN NULL
                     ELSE UPPER(LEFT(c.customer_lname, 1)) + N'.' END              AS customer_last_initial,
                CASE WHEN c.customer_email LIKE N'%[^xX]%'          -- not fully masked
                     THEN CONVERT(CHAR(64), HASHBYTES('SHA2_256', LOWER(c.customer_email)), 2)
                END                                                                AS customer_email_hash,
                ISNULL(c.customer_segment, N'Unknown')                             AS customer_segment,
                ISNULL(c.customer_city, N'Unknown')                                AS customer_city,
                CASE WHEN c.customer_state IS NULL
                          OR c.customer_state NOT LIKE N'%[^0-9]%' THEN N'Unknown'  -- all digits = junk
                     ELSE c.customer_state END                                     AS customer_state,
                CASE WHEN c.customer_country IS NULL THEN N'Unknown'
                     WHEN c.customer_country IN (N'EE. UU.', N'EE.UU.', N'USA') THEN N'United States'
                     ELSE c.customer_country END                                   AS customer_country,

                ISNULL(c.market, N'Unknown')                                       AS market,
                ISNULL(c.order_region, N'Unknown')                                 AS order_region,
                ISNULL(c.order_country, N'Unknown')                                AS order_country,
                ISNULL(c.order_state, N'Unknown')                                  AS order_state,
                ISNULL(c.order_city, N'Unknown')                                   AS order_city,
                TRY_CAST(c.latitude AS DECIMAL(9,6))                               AS latitude,
                TRY_CAST(c.longitude AS DECIMAL(9,6))                              AS longitude,

                ISNULL(c.product_name, N'Unknown')                                 AS product_name,
                TRY_CAST(c.product_price AS DECIMAL(14,2))                         AS product_price,
                TRY_CAST(c.product_status AS TINYINT)                              AS product_status,
                c.product_image                                                    AS product_image,
                TRY_CAST(COALESCE(c.category_id, c.product_category_id) AS INT)    AS category_id,
                ISNULL(c.category_name, N'Unknown')                                AS category_name,
                TRY_CAST(c.department_id AS INT)                                   AS department_id,
                ISNULL(c.department_name, N'Unknown')                              AS department_name,

                ISNULL(UPPER(REPLACE(c.payment_type, N' ', N'_')), N'UNKNOWN')     AS payment_type,
                ISNULL(UPPER(REPLACE(c.order_status, N' ', N'_')), N'UNKNOWN')     AS order_status,
                ISNULL(c.delivery_status, N'Unknown')                              AS delivery_status,
                ISNULL(c.shipping_mode, N'Unknown')                                AS shipping_mode,

                TRY_CAST(c.days_for_shipping_real AS SMALLINT)                     AS days_for_shipping_real,
                TRY_CAST(c.days_for_shipment_scheduled AS SMALLINT)                AS days_for_shipment_scheduled,
                TRY_CAST(c.late_delivery_risk AS TINYINT)                          AS late_delivery_risk,

                TRY_CAST(c.order_item_quantity AS SMALLINT)                        AS order_item_quantity,
                TRY_CAST(c.order_item_product_price AS DECIMAL(14,2))              AS order_item_product_price,
                TRY_CAST(c.sales AS DECIMAL(14,2))                                 AS sales,
                TRY_CAST(c.order_item_discount AS DECIMAL(14,2))                   AS order_item_discount,
                TRY_CAST(c.order_item_discount_rate AS DECIMAL(9,4))               AS order_item_discount_rate,
                TRY_CAST(c.order_item_total AS DECIMAL(14,2))                      AS order_item_total,
                TRY_CAST(c.sales_per_customer AS DECIMAL(14,2))                    AS sales_per_customer,
                TRY_CAST(c.order_profit_per_order AS DECIMAL(14,2))                AS order_profit_per_order,
                TRY_CAST(c.benefit_per_order AS DECIMAL(14,2))                     AS benefit_per_order,
                TRY_CAST(c.order_item_profit_ratio AS DECIMAL(12,4))               AS order_item_profit_ratio,

                -- raw grain text kept only for the reject log
                c.order_item_id                                                    AS order_item_id_raw,
                c.order_id                                                         AS order_id_raw
            FROM #clean AS c
        ) AS t;

        -- ---- Step 4: rejects ---------------------------------------------------------
        SET @step = N'write dq_rejects';
        INSERT silver.dq_rejects (bronze_row_id, order_item_id_raw, order_id_raw, reject_reason)
        SELECT  x.bronze_row_id, x.order_item_id_raw, x.order_id_raw,
                CASE WHEN x.order_item_id  IS NULL THEN N'INVALID_ORDER_ITEM_ID'
                     WHEN x.order_id       IS NULL THEN N'INVALID_ORDER_ID'
                     WHEN x.order_datetime IS NULL THEN N'INVALID_ORDER_DATE'
                     ELSE N'DUPLICATE_ORDER_ITEM_ID' END
        FROM    #typed AS x
        WHERE   x.order_item_id  IS NULL
             OR x.order_id       IS NULL
             OR x.order_datetime IS NULL
             OR x.rn > 1;
        SET @reject_rows = @@ROWCOUNT;

        -- ---- Step 5: load silver.order_items ------------------------------------------
        SET @step = N'insert silver.order_items';
        SET @step_start = SYSDATETIME();

        INSERT silver.order_items
        (
            order_item_id, order_id, customer_id, product_card_id,
            order_datetime, order_date, shipping_datetime, shipping_date,
            customer_first_name, customer_last_initial, customer_email_hash,
            customer_segment, customer_city, customer_state, customer_country,
            market, order_region, order_country, order_state, order_city, latitude, longitude,
            product_name, product_price, product_status, product_image,
            category_id, category_name, department_id, department_name,
            payment_type, order_status, delivery_status, shipping_mode,
            days_for_shipping_real, days_for_shipment_scheduled, shipping_variance_days, late_delivery_risk,
            order_item_quantity, order_item_product_price, sales, order_item_discount,
            order_item_discount_rate, order_item_total, sales_per_customer,
            order_profit_per_order, benefit_per_order, order_item_profit_ratio,
            is_late_delivery, is_fraud, is_cancelled, is_negative_profit, is_discounted,
            is_amount_consistent, bronze_row_id
        )
        SELECT
            x.order_item_id, x.order_id, x.customer_id, x.product_card_id,
            x.order_datetime, CAST(x.order_datetime AS DATE),
            x.shipping_datetime, CAST(x.shipping_datetime AS DATE),
            x.customer_first_name, x.customer_last_initial, x.customer_email_hash,
            x.customer_segment, x.customer_city, x.customer_state, x.customer_country,
            x.market, x.order_region, x.order_country, x.order_state, x.order_city, x.latitude, x.longitude,
            x.product_name, x.product_price, x.product_status, x.product_image,
            x.category_id, x.category_name, x.department_id, x.department_name,
            x.payment_type, x.order_status, x.delivery_status, x.shipping_mode,
            x.days_for_shipping_real, x.days_for_shipment_scheduled,
            x.days_for_shipping_real - x.days_for_shipment_scheduled,          -- shipping_variance_days
            x.late_delivery_risk,
            x.order_item_quantity, x.order_item_product_price, x.sales, x.order_item_discount,
            x.order_item_discount_rate, x.order_item_total, x.sales_per_customer,
            x.order_profit_per_order, x.benefit_per_order, x.order_item_profit_ratio,
            CASE WHEN x.late_delivery_risk = 1 THEN 1 ELSE 0 END,              -- is_late_delivery
            CASE WHEN x.order_status = N'SUSPECTED_FRAUD' THEN 1 ELSE 0 END,   -- is_fraud
            CASE WHEN x.order_status = N'CANCELED' THEN 1 ELSE 0 END,          -- is_cancelled
            CASE WHEN x.order_profit_per_order < 0 THEN 1 ELSE 0 END,          -- is_negative_profit
            CASE WHEN x.order_item_discount > 0 THEN 1 ELSE 0 END,             -- is_discounted
            CASE WHEN ABS(ISNULL(x.sales,0) - ISNULL(x.order_item_discount,0)
                          - ISNULL(x.order_item_total,0)) <= 0.02 THEN 1 ELSE 0 END,
            x.bronze_row_id
        FROM #typed AS x
        WHERE x.order_item_id  IS NOT NULL
          AND x.order_id       IS NOT NULL
          AND x.order_datetime IS NOT NULL
          AND x.rn = 1;
        SET @silver_rows = @@ROWCOUNT;

        INSERT audit.etl_log (run_id, layer, step_name, status, rows_affected, duration_sec, message)
        VALUES (@run_id, N'silver', N'insert silver.order_items', N'SUCCESS', @silver_rows,
                DATEDIFF_BIG(MILLISECOND, @step_start, SYSDATETIME()) / 1000.0,
                CONCAT(N'rejected=', @reject_rows));

        -- ---- Step 6: reconciliation -------------------------------------------------------
        SET @step = N'reconcile bronze = silver + rejects';
        PRINT '>> bronze rows : ' + CAST(@bronze_rows AS NVARCHAR(20));
        PRINT '>> silver rows : ' + CAST(@silver_rows AS NVARCHAR(20));
        PRINT '>> rejected    : ' + CAST(@reject_rows AS NVARCHAR(20));
        IF @bronze_rows <> @silver_rows + @reject_rows
            THROW 50003, 'Reconciliation failed: bronze <> silver + rejects.', 1;

        DROP TABLE #clean;
        DROP TABLE #typed;

        INSERT audit.etl_log (run_id, layer, step_name, status, rows_affected, duration_sec, message)
        VALUES (@run_id, N'silver', N'load_silver', N'SUCCESS', @silver_rows,
                DATEDIFF_BIG(MILLISECOND, @batch_start, SYSDATETIME()) / 1000.0,
                CONCAT(N'bronze=', @bronze_rows, N'; rejected=', @reject_rows));

        PRINT '>> SILVER load completed in '
            + CAST(DATEDIFF(SECOND, @batch_start, SYSDATETIME()) AS NVARCHAR(20)) + ' seconds.';
    END TRY
    BEGIN CATCH
        INSERT audit.etl_log (run_id, layer, step_name, status, duration_sec, message)
        VALUES (@run_id, N'silver', ISNULL(@step, N'load_silver'), N'FAILED',
                DATEDIFF_BIG(MILLISECOND, @batch_start, SYSDATETIME()) / 1000.0,
                LEFT(CONCAT(N'Error ', ERROR_NUMBER(), N' (line ', ERROR_LINE(), N'): ', ERROR_MESSAGE()), 4000));

        PRINT '!! SILVER load FAILED at step: ' + ISNULL(@step, N'?');
        PRINT '!! Error ' + CAST(ERROR_NUMBER() AS NVARCHAR(10)) + ': ' + ERROR_MESSAGE();
        THROW;
    END CATCH
END;
GO

PRINT 'proc_load_silver.sql complete. Run: EXEC silver.load_silver;';
GO
