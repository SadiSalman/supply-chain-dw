"""Shared definition of the DataCo Supply Chain CSV (53 columns, in file order)."""

EXPECTED_COLUMNS = [
    "Type", "Days for shipping (real)", "Days for shipment (scheduled)",
    "Benefit per order", "Sales per customer", "Delivery Status",
    "Late_delivery_risk", "Category Id", "Category Name", "Customer City",
    "Customer Country", "Customer Email", "Customer Fname", "Customer Id",
    "Customer Lname", "Customer Password", "Customer Segment", "Customer State",
    "Customer Street", "Customer Zipcode", "Department Id", "Department Name",
    "Latitude", "Longitude", "Market", "Order City", "Order Country",
    "Order Customer Id", "order date (DateOrders)", "Order Id",
    "Order Item Cardprod Id", "Order Item Discount", "Order Item Discount Rate",
    "Order Item Id", "Order Item Product Price", "Order Item Profit Ratio",
    "Order Item Quantity", "Sales", "Order Item Total", "Order Profit Per Order",
    "Order Region", "Order State", "Order Status", "Order Zipcode",
    "Product Card Id", "Product Category Id", "Product Description",
    "Product Image", "Product Name", "Product Price", "Product Status",
    "shipping date (DateOrders)", "Shipping Mode",
]

# CSV header -> bronze snake_case column (same order as bronze.dataco_supply_chain)
BRONZE_COLUMNS = [
    "payment_type", "days_for_shipping_real", "days_for_shipment_scheduled",
    "benefit_per_order", "sales_per_customer", "delivery_status",
    "late_delivery_risk", "category_id", "category_name", "customer_city",
    "customer_country", "customer_email", "customer_fname", "customer_id",
    "customer_lname", "customer_password", "customer_segment", "customer_state",
    "customer_street", "customer_zipcode", "department_id", "department_name",
    "latitude", "longitude", "market", "order_city", "order_country",
    "order_customer_id", "order_date", "order_id", "order_item_cardprod_id",
    "order_item_discount", "order_item_discount_rate", "order_item_id",
    "order_item_product_price", "order_item_profit_ratio", "order_item_quantity",
    "sales", "order_item_total", "order_profit_per_order", "order_region",
    "order_state", "order_status", "order_zipcode", "product_card_id",
    "product_category_id", "product_description", "product_image",
    "product_name", "product_price", "product_status", "shipping_date",
    "shipping_mode",
]

assert len(EXPECTED_COLUMNS) == len(BRONZE_COLUMNS) == 53

DATE_FORMAT = "%m/%d/%Y %H:%M"   # e.g. 1/31/2018 22:56
CSV_ENCODING = "ISO-8859-1"
GRAIN_COLUMN = "Order Item Id"
