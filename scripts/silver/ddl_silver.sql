/*
===============================================================================
Script    : scripts/silver/ddl_silver.sql
Purpose   : Cleansed, strongly-typed, de-duplicated tables of the silver layer.
Grain     : silver.order_items  -> one row per order line item (order_item_id)
            silver.dq_rejects   -> one row per rejected bronze row
Params    : none
Depends on: init_database.sql, bronze/ddl_bronze.sql
Idempotent: YES (drops and recreates both tables).

Design decisions
  * PII: customer_password and customer_street are DROPPED; the e-mail is
    replaced by a SHA-256 hash (NULL when the source is already masked), the
    last name is reduced to an initial. Zip codes are dropped (very sparse).
  * Boolean flags are BIT and derived once here so gold/BI never re-derive them.
  * Unknown geography / category text is set to 'Unknown' (never NULL) so that
    gold dimension joins never lose rows to NULL comparisons.
===============================================================================
*/
USE SupplyChainDW;
GO

IF OBJECT_ID(N'silver.order_items', N'U') IS NOT NULL DROP TABLE silver.order_items;
GO
IF OBJECT_ID(N'silver.dq_rejects', N'U') IS NOT NULL DROP TABLE silver.dq_rejects;
GO

CREATE TABLE silver.order_items
(
    -- keys -----------------------------------------------------------------
    order_item_id               INT            NOT NULL CONSTRAINT pk_silver_order_items PRIMARY KEY,
    order_id                    INT            NOT NULL,
    customer_id                 INT            NULL,
    product_card_id             INT            NULL,

    -- dates ----------------------------------------------------------------
    order_datetime              DATETIME2(0)   NOT NULL,
    order_date                  DATE           NOT NULL,
    shipping_datetime           DATETIME2(0)   NULL,
    shipping_date               DATE           NULL,

    -- customer (PII-safe) ----------------------------------------------------
    customer_first_name         NVARCHAR(100)  NULL,
    customer_last_initial       NCHAR(2)       NULL,   -- e.g. 'S.'
    customer_email_hash         CHAR(64)       NULL,   -- SHA-256 hex, NULL if masked in source
    customer_segment            NVARCHAR(50)   NOT NULL,
    customer_city               NVARCHAR(100)  NOT NULL,
    customer_state              NVARCHAR(50)   NOT NULL,
    customer_country            NVARCHAR(100)  NOT NULL,

    -- order destination geography ------------------------------------------
    market                      NVARCHAR(50)   NOT NULL,
    order_region                NVARCHAR(100)  NOT NULL,
    order_country               NVARCHAR(100)  NOT NULL,
    order_state                 NVARCHAR(100)  NOT NULL,
    order_city                  NVARCHAR(100)  NOT NULL,
    latitude                    DECIMAL(9,6)   NULL,
    longitude                   DECIMAL(9,6)   NULL,

    -- product ----------------------------------------------------------------
    product_name                NVARCHAR(300)  NOT NULL,
    product_price               DECIMAL(14,2)  NULL,
    product_status              TINYINT        NULL,   -- 1 = discontinued flag in source
    product_image               NVARCHAR(500)  NULL,
    category_id                 INT            NULL,
    category_name               NVARCHAR(100)  NOT NULL,
    department_id               INT            NULL,
    department_name             NVARCHAR(100)  NOT NULL,

    -- order / shipping descriptors -------------------------------------------
    payment_type                NVARCHAR(30)   NOT NULL,
    order_status                NVARCHAR(30)   NOT NULL,   -- UPPER_SNAKE
    delivery_status             NVARCHAR(50)   NOT NULL,
    shipping_mode               NVARCHAR(50)   NOT NULL,

    -- shipping measures --------------------------------------------------------
    days_for_shipping_real      SMALLINT       NULL,
    days_for_shipment_scheduled SMALLINT       NULL,
    shipping_variance_days      SMALLINT       NULL,   -- real - scheduled (>0 = late)
    late_delivery_risk          TINYINT        NULL,   -- source flag 0/1

    -- financial measures -------------------------------------------------------
    order_item_quantity         SMALLINT       NULL,
    order_item_product_price    DECIMAL(14,2)  NULL,
    sales                       DECIMAL(14,2)  NULL,   -- gross sales (price x qty)
    order_item_discount         DECIMAL(14,2)  NULL,
    order_item_discount_rate    DECIMAL(9,4)   NULL,
    order_item_total            DECIMAL(14,2)  NULL,   -- net of discount
    sales_per_customer          DECIMAL(14,2)  NULL,
    order_profit_per_order      DECIMAL(14,2)  NULL,   -- profit of the line item
    benefit_per_order           DECIMAL(14,2)  NULL,
    order_item_profit_ratio     DECIMAL(12,4)  NULL,

    -- derived flags ------------------------------------------------------------
    is_late_delivery            BIT            NOT NULL,
    is_fraud                    BIT            NOT NULL,
    is_cancelled                BIT            NOT NULL,
    is_negative_profit          BIT            NOT NULL,
    is_discounted               BIT            NOT NULL,
    is_amount_consistent        BIT            NOT NULL,  -- sales - discount ~= order_item_total

    -- audit ----------------------------------------------------------------------
    bronze_row_id               BIGINT         NOT NULL,
    dwh_load_timestamp          DATETIME2(0)   NOT NULL CONSTRAINT df_silver_oi_load_ts DEFAULT SYSDATETIME()
);
GO

CREATE INDEX ix_silver_oi_order_id        ON silver.order_items (order_id);
CREATE INDEX ix_silver_oi_customer_id     ON silver.order_items (customer_id);
CREATE INDEX ix_silver_oi_product_card_id ON silver.order_items (product_card_id);
CREATE INDEX ix_silver_oi_order_date      ON silver.order_items (order_date);
GO

CREATE TABLE silver.dq_rejects
(
    reject_id         INT IDENTITY(1,1) CONSTRAINT pk_silver_dq_rejects PRIMARY KEY,
    bronze_row_id     BIGINT        NOT NULL,
    order_item_id_raw NVARCHAR(50)  NULL,
    order_id_raw      NVARCHAR(50)  NULL,
    reject_reason     NVARCHAR(100) NOT NULL,  -- INVALID_ORDER_ITEM_ID | INVALID_ORDER_ID | INVALID_ORDER_DATE | DUPLICATE_ORDER_ITEM_ID
    rejected_at       DATETIME2(0)  NOT NULL CONSTRAINT df_silver_rej_at DEFAULT SYSDATETIME()
);
GO

PRINT 'ddl_silver.sql complete.';
GO
