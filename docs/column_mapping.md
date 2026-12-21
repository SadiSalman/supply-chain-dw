# CSV header -> bronze column -> silver column

| # | CSV header | bronze column | silver column / treatment |
|--:|---|---|---|
| 1 | Type | payment_type | payment_type (UPPER_SNAKE) |
| 2 | Days for shipping (real) | days_for_shipping_real | days_for_shipping_real (SMALLINT) |
| 3 | Days for shipment (scheduled) | days_for_shipment_scheduled | days_for_shipment_scheduled |
| 4 | Benefit per order | benefit_per_order | benefit_per_order (DECIMAL) |
| 5 | Sales per customer | sales_per_customer | sales_per_customer |
| 6 | Delivery Status | delivery_status | delivery_status |
| 7 | Late_delivery_risk | late_delivery_risk | late_delivery_risk, is_late_delivery |
| 8 | Category Id | category_id | category_id |
| 9 | Category Name | category_name | category_name |
| 10 | Customer City | customer_city | customer_city |
| 11 | Customer Country | customer_country | customer_country ('EE. UU.' -> United States) |
| 12 | Customer Email | customer_email | customer_email_hash (SHA-256, NULL if masked) |
| 13 | Customer Fname | customer_fname | customer_first_name |
| 14 | Customer Id | customer_id | customer_id |
| 15 | Customer Lname | customer_lname | customer_last_initial |
| 16 | Customer Password | customer_password | **dropped** |
| 17 | Customer Segment | customer_segment | customer_segment |
| 18 | Customer State | customer_state | customer_state (all-digit junk -> Unknown) |
| 19 | Customer Street | customer_street | **dropped** |
| 20 | Customer Zipcode | customer_zipcode | **dropped** |
| 21 | Department Id | department_id | department_id |
| 22 | Department Name | department_name | department_name |
| 23 | Latitude | latitude | latitude |
| 24 | Longitude | longitude | longitude |
| 25 | Market | market | market |
| 26 | Order City | order_city | order_city |
| 27 | Order Country | order_country | order_country |
| 28 | Order Customer Id | order_customer_id | not carried (duplicate of Customer Id) |
| 29 | order date (DateOrders) | order_date | order_datetime, order_date |
| 30 | Order Id | order_id | order_id |
| 31 | Order Item Cardprod Id | order_item_cardprod_id | not carried (duplicate of Product Card Id) |
| 32 | Order Item Discount | order_item_discount | order_item_discount |
| 33 | Order Item Discount Rate | order_item_discount_rate | order_item_discount_rate |
| 34 | Order Item Id | order_item_id | order_item_id (**grain / PK**) |
| 35 | Order Item Product Price | order_item_product_price | order_item_product_price |
| 36 | Order Item Profit Ratio | order_item_profit_ratio | order_item_profit_ratio |
| 37 | Order Item Quantity | order_item_quantity | order_item_quantity |
| 38 | Sales | sales | sales (gross sales) |
| 39 | Order Item Total | order_item_total | order_item_total (net sales) |
| 40 | Order Profit Per Order | order_profit_per_order | order_profit_per_order, is_negative_profit |
| 41 | Order Region | order_region | order_region |
| 42 | Order State | order_state | order_state |
| 43 | Order Status | order_status | order_status (UPPER_SNAKE), is_fraud, is_cancelled |
| 44 | Order Zipcode | order_zipcode | **dropped** (almost entirely empty) |
| 45 | Product Card Id | product_card_id | product_card_id |
| 46 | Product Category Id | product_category_id | folded into category_id (COALESCE) |
| 47 | Product Description | product_description | **dropped** (empty in source) |
| 48 | Product Image | product_image | product_image |
| 49 | Product Name | product_name | product_name |
| 50 | Product Price | product_price | product_price |
| 51 | Product Status | product_status | product_status |
| 52 | shipping date (DateOrders) | shipping_date | shipping_datetime, shipping_date |
| 53 | Shipping Mode | shipping_mode | shipping_mode |

Derived in silver: `shipping_variance_days`, `is_late_delivery`, `is_fraud`, `is_cancelled`,
`is_negative_profit`, `is_discounted`, `is_amount_consistent`.
