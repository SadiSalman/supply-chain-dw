/*
===============================================================================
Script    : scripts/bronze/ddl_bronze.sql
Purpose   : Raw landing table for DataCoSupplyChainDataset.csv (53 columns).
            Every source column is stored as NVARCHAR so that NO row is ever
            rejected for a type problem; typing happens in the silver layer.
Grain     : one row per CSV line (= one order line item; Order Item Id).
Params    : none
Depends on: scripts/init_database.sql
Idempotent: YES (drops and recreates the table / view).

Objects
  bronze.dataco_supply_chain        raw table (53 source columns + 3 audit)
  bronze.v_dataco_supply_chain_load view exposing ONLY the 53 source columns.
                                    BULK INSERT targets this view so the audit
                                    columns are filled by their defaults.

Column mapping : CSV header -> snake_case (see docs/column_mapping.md)
Encoding note  : the Kaggle file is ISO-8859-1 / Windows-1252, NOT UTF-8.
===============================================================================
*/
USE SupplyChainDW;
GO

IF OBJECT_ID(N'bronze.v_dataco_supply_chain_load', N'V') IS NOT NULL
    DROP VIEW bronze.v_dataco_supply_chain_load;
GO
IF OBJECT_ID(N'bronze.dataco_supply_chain', N'U') IS NOT NULL
    DROP TABLE bronze.dataco_supply_chain;
GO

CREATE TABLE bronze.dataco_supply_chain
(
    -- ---- 53 source columns, in CSV order (all raw text) -------------------
    payment_type                NVARCHAR(50)   NULL,  -- Type
    days_for_shipping_real      NVARCHAR(50)   NULL,  -- Days for shipping (real)
    days_for_shipment_scheduled NVARCHAR(50)   NULL,  -- Days for shipment (scheduled)
    benefit_per_order           NVARCHAR(50)   NULL,  -- Benefit per order
    sales_per_customer          NVARCHAR(50)   NULL,  -- Sales per customer
    delivery_status             NVARCHAR(100)  NULL,  -- Delivery Status
    late_delivery_risk          NVARCHAR(50)   NULL,  -- Late_delivery_risk
    category_id                 NVARCHAR(50)   NULL,  -- Category Id
    category_name               NVARCHAR(200)  NULL,  -- Category Name
    customer_city               NVARCHAR(200)  NULL,  -- Customer City
    customer_country            NVARCHAR(200)  NULL,  -- Customer Country
    customer_email              NVARCHAR(200)  NULL,  -- Customer Email   (PII)
    customer_fname              NVARCHAR(200)  NULL,  -- Customer Fname   (PII)
    customer_id                 NVARCHAR(50)   NULL,  -- Customer Id
    customer_lname              NVARCHAR(200)  NULL,  -- Customer Lname   (PII)
    customer_password           NVARCHAR(200)  NULL,  -- Customer Password (PII / secret)
    customer_segment            NVARCHAR(100)  NULL,  -- Customer Segment
    customer_state              NVARCHAR(100)  NULL,  -- Customer State
    customer_street             NVARCHAR(500)  NULL,  -- Customer Street  (PII)
    customer_zipcode            NVARCHAR(50)   NULL,  -- Customer Zipcode
    department_id               NVARCHAR(50)   NULL,  -- Department Id
    department_name             NVARCHAR(200)  NULL,  -- Department Name
    latitude                    NVARCHAR(50)   NULL,  -- Latitude
    longitude                   NVARCHAR(50)   NULL,  -- Longitude
    market                      NVARCHAR(100)  NULL,  -- Market
    order_city                  NVARCHAR(200)  NULL,  -- Order City
    order_country               NVARCHAR(200)  NULL,  -- Order Country
    order_customer_id           NVARCHAR(50)   NULL,  -- Order Customer Id
    order_date                  NVARCHAR(50)   NULL,  -- order date (DateOrders)
    order_id                    NVARCHAR(50)   NULL,  -- Order Id
    order_item_cardprod_id      NVARCHAR(50)   NULL,  -- Order Item Cardprod Id
    order_item_discount         NVARCHAR(50)   NULL,  -- Order Item Discount
    order_item_discount_rate    NVARCHAR(50)   NULL,  -- Order Item Discount Rate
    order_item_id               NVARCHAR(50)   NULL,  -- Order Item Id  (GRAIN)
    order_item_product_price    NVARCHAR(50)   NULL,  -- Order Item Product Price
    order_item_profit_ratio     NVARCHAR(50)   NULL,  -- Order Item Profit Ratio
    order_item_quantity         NVARCHAR(50)   NULL,  -- Order Item Quantity
    sales                       NVARCHAR(50)   NULL,  -- Sales
    order_item_total            NVARCHAR(50)   NULL,  -- Order Item Total
    order_profit_per_order      NVARCHAR(50)   NULL,  -- Order Profit Per Order
    order_region                NVARCHAR(200)  NULL,  -- Order Region
    order_state                 NVARCHAR(200)  NULL,  -- Order State
    order_status                NVARCHAR(100)  NULL,  -- Order Status
    order_zipcode               NVARCHAR(50)   NULL,  -- Order Zipcode
    product_card_id             NVARCHAR(50)   NULL,  -- Product Card Id
    product_category_id         NVARCHAR(50)   NULL,  -- Product Category Id
    product_description         NVARCHAR(2000) NULL,  -- Product Description (empty in source)
    product_image               NVARCHAR(1000) NULL,  -- Product Image
    product_name                NVARCHAR(500)  NULL,  -- Product Name
    product_price               NVARCHAR(50)   NULL,  -- Product Price
    product_status              NVARCHAR(50)   NULL,  -- Product Status
    shipping_date               NVARCHAR(50)   NULL,  -- shipping date (DateOrders)
    shipping_mode               NVARCHAR(100)  NULL,  -- Shipping Mode

    -- ---- audit metadata ------------------------------------------------------
    dwh_load_timestamp          DATETIME2(0)   NOT NULL
        CONSTRAINT df_bronze_dataco_load_ts DEFAULT SYSDATETIME(),
    dwh_source_file             NVARCHAR(500)  NOT NULL
        CONSTRAINT df_bronze_dataco_src_file DEFAULT N'unknown',
    dwh_row_id                  BIGINT IDENTITY(1,1) NOT NULL,

    CONSTRAINT pk_bronze_dataco_supply_chain PRIMARY KEY CLUSTERED (dwh_row_id)
);
GO

-- View with ONLY the 53 file columns. BULK INSERT requires the target's column
-- list to match the file; targeting the view lets audit columns use defaults.
CREATE VIEW bronze.v_dataco_supply_chain_load
AS
SELECT
    payment_type, days_for_shipping_real, days_for_shipment_scheduled,
    benefit_per_order, sales_per_customer, delivery_status, late_delivery_risk,
    category_id, category_name, customer_city, customer_country, customer_email,
    customer_fname, customer_id, customer_lname, customer_password,
    customer_segment, customer_state, customer_street, customer_zipcode,
    department_id, department_name, latitude, longitude, market, order_city,
    order_country, order_customer_id, order_date, order_id,
    order_item_cardprod_id, order_item_discount, order_item_discount_rate,
    order_item_id, order_item_product_price, order_item_profit_ratio,
    order_item_quantity, sales, order_item_total, order_profit_per_order,
    order_region, order_state, order_status, order_zipcode, product_card_id,
    product_category_id, product_description, product_image, product_name,
    product_price, product_status, shipping_date, shipping_mode
FROM bronze.dataco_supply_chain;
GO

PRINT 'ddl_bronze.sql complete.';
GO
