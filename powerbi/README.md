# Power BI - build guide

> **The `.pbix` file is a binary that only Power BI Desktop can create, so it is not in this repo.**
> Everything needed to build `supply_chain_analytics.pbix` in about 30 minutes is here. Save it into this folder.
> Add `*.pbix` to Git only if it is small. A Power BI Project (`.pbip`) diffs better under version control.

Files: [`power_query_m.pq`](power_query_m.pq) - [`dax_measures.dax`](dax_measures.dax) - this guide.

## 1. Connect
1. *Get data > SQL Server*, server = your instance, database `SupplyChainDW`, **Import** mode.
2. Select the 7 `gold` views (`fact_order_items`, `dim_customers`, `dim_products`, `dim_geography`,
   `dim_shipping`, `dim_order_status`, `dim_date`), or use the M in `power_query_m.pq`.

## 2. Model (star schema, all single-direction, many-to-one from fact to dim)

| From (fact) | To (dimension) | State |
|---|---|---|
| `fact_order_items[customer_key]` | `dim_customers[customer_key]` | Active |
| `fact_order_items[product_key]` | `dim_products[product_key]` | Active |
| `fact_order_items[geography_key]` | `dim_geography[geography_key]` | Active |
| `fact_order_items[shipping_key]` | `dim_shipping[shipping_key]` | Active |
| `fact_order_items[order_status_key]` | `dim_order_status[order_status_key]` | Active |
| `fact_order_items[order_date_key]` | `dim_date[date_key]` | **Active** (order date) |
| `fact_order_items[ship_date_key]` | `dim_date[date_key]` | **Inactive** (use `USERELATIONSHIP`) |

* Mark `dim_date` as the **date table** (column `full_date`).
* Sort `month_name` by `month_number`, `day_name` by `day_of_week_number`.
* Hide all key columns and the `is_*` flag columns in report view. Expose measures only.
* Format: rates as `0.0%`, money as `$#,0`.

## 3. Measures
Create a `_Measures` table and paste [`dax_measures.dax`](dax_measures.dax) (27 measures in 5 display folders:
Core, Delivery KPIs, Profitability & Discounting, Risk & Fraud, Time Intelligence).

## 4. Dashboard wireframes (3 pages, 16:9)

### Page 1 - Executive Overview
```
+--------------------------------------------------------------------------------+
| SUPPLY CHAIN OVERVIEW                [Year v] [Market v] [Customer Segment v]  |
+------------+------------+------------+------------+------------+---------------+
| Net Sales  | Total      | Net Profit | Late Deliv.| Fraud +    | Avg Order     |
|  (card)    | Profit     | Margin %   | Rate %     | Cancel %   | Value         |
+------------+------------+------------+------------+------------+---------------+
| Net Sales & Profit by month (line + clustered column)  | Net Sales by Market   |
| axis: dim_date[year_month]                              | (map or filled map)   |
|                                                         | location: country     |
+---------------------------------------------------------+-----------------------+
| Top 10 Categories by Net Sales (bar)                    | YoY % (KPI visual)    |
+---------------------------------------------------------+-----------------------+
```
Drill-through: right-click a market -> **Page 2** filtered to that market.

### Page 2 - Delivery Performance (Q1, Q4)
```
+--------------------------------------------------------------------------------+
| DELIVERY PERFORMANCE                 [Year v] [Region v] [Shipping Mode v]     |
+--------------+--------------+----------------+----------------------------------+
| Late Delivery| On-Time SLA  | Avg Shipping   | SLA Gap (pts)  (gauge, target    |
| Rate %       | %            | Variance (days)|  95%)                            |
+--------------+--------------+----------------+----------------------------------+
| Late Delivery Rate % by Shipping Mode (bar)   | Late Rate % by Region (bar,      |
| legend: dim_shipping[delivery_status]          | sorted desc)                     |
+------------------------------------------------+---------------------------------+
| Matrix: Region (rows) x Shipping Mode (cols), value = Late Delivery Rate %         |
| conditional formatting: red scale                                                 |
+-----------------------------------------------------------------------------------+
| Line: Avg Shipping Variance by month, split by shipping mode                       |
+-----------------------------------------------------------------------------------+
```

### Page 3 - Profitability & Risk (Q2, Q3, Q5, Q7, Q8)
```
+--------------------------------------------------------------------------------+
| PROFITABILITY & RISK               [Year v] [Department v] [Payment Type v]    |
+-----------+-----------+------------+------------+----------------+-------------+
| Discount  | Discount  | Neg.-Margin| Fraud Rate | Cancellation   | Sales at    |
| Rate %    | Leakage   | Line %     | %          | Rate %         | Risk        |
+-----------+-----------+------------+------------+----------------+-------------+
| Scatter: Category                                  | Fraud % + Cancel % by      |
| X = Gross Sales, Y = Net Profit Margin %,          | Market (stacked bar)       |
| size = Discount Rate (weighted) %                  |                            |
| (bottom-right = high volume, low margin)           |                            |
+----------------------------------------------------+----------------------------+
| Table: Category | Gross Sales | Discount % | Profit | Margin % (data bars,        |
| red font if margin < 0)                           | Fraud rate by Customer     |
|                                                   | Segment (column)           |
+---------------------------------------------------+----------------------------+
```
Tooltip page: category -> mini line of margin by month.

## 5. Validation before you publish
Tie out to SQL: `Order Lines` = `SELECT COUNT(*) FROM gold.fact_order_items` and `Gross Sales` =
`SELECT SUM(gross_sales) FROM gold.fact_order_items`. They must match exactly.
