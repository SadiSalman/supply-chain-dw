# 01 - Business Requirements

**Project:** Supply Chain Data Warehouse & Analytics (DataCo dataset)
**Stack:** SQL Server (T-SQL) - Medallion (Bronze / Silver / Gold) - Power BI
**Grain of the model:** one row per **order line item** (`Order Item Id`)

## 1. Business context

DataCo is a global retailer of sporting goods, apparel and fan merchandise selling into five markets
(Africa, Europe, LATAM, Pacific Asia, USCA). Operations, finance and risk teams currently read raw ERP/CRM
exports. They need one trusted model to manage **delivery reliability, profitability and order risk**.

## 2. Business questions

The three core questions from the brief, plus five more.

| # | Theme | Question | Main fields |
|---|---|---|---|
| Q1 | Delivery performance | Which **shipping modes and regions** have the highest late-delivery rate? | `shipping_mode`, `region`, `is_late_delivery` |
| Q2 | Profitability vs. volume | Which **product categories** sell the most but earn thin or negative margin because of discounting? | `category_name`, `gross_sales`, `profit_amount`, `discount_rate` |
| Q3 | Customer & order risk | What share of orders are **suspected fraud** or **cancelled**, and in which **markets, regions, segments**? | `order_status`, `is_fraud`, `is_cancelled`, `market`, `customer_segment` |
| Q4 | Shipping lead-time variance | How far do **actual** shipping days deviate from **scheduled**, by mode, and is the gap growing over time? | `shipping_variance_days`, `shipping_mode`, `year_month` |
| Q5 | Regional profitability | Which **regions / countries** are most and least profitable (profit margin and profit per order)? | `region`, `country`, `profit_amount`, `net_sales` |
| Q6 | Category velocity | Which categories and products have the highest **units per month**, and which are slow movers? | `category_name`, `quantity`, `year_month` |
| Q7 | Discount leakage | How much revenue is given away in discounts, and does deeper discounting lead to loss-making lines? | `discount_amount`, `discount_rate`, `is_negative_profit` |
| Q8 | Payment type & risk | Do certain **payment types** (DEBIT, TRANSFER, CASH, PAYMENT) correlate with fraud or cancellation? | `payment_type`, `is_fraud`, `is_cancelled` |

## 3. KPI definitions

All rates are computed on **order line items** unless stated. "Active" lines exclude `CANCELED` and
`SUSPECTED_FRAUD` where noted.

| KPI | Definition | Formula |
|---|---|---|
| Gross Sales | Price x quantity before discount | `SUM(gross_sales)` |
| Net Sales | Sales after discount | `SUM(net_sales)` |
| Total Profit | Profit of the lines | `SUM(profit_amount)` |
| Net Profit Margin % | Profit as a share of net sales | `SUM(profit_amount) / SUM(net_sales)` |
| Late Delivery Rate % | Share of lines flagged late | `SUM(is_late_delivery) / COUNT(order_item_id)` |
| On-Time Delivery SLA % | Share of lines delivered on or before schedule (active lines) | `1 - Late Delivery Rate` on active lines. **Target: 95%** (assumption, adjust to the business) |
| Avg Shipping Variance (days) | Mean of actual minus scheduled days | `AVERAGE(shipping_variance_days)` |
| Fraud Rate % | Share of lines with status `SUSPECTED_FRAUD` | `SUM(is_fraud) / COUNT(order_item_id)` |
| Cancellation Rate % | Share of lines with status `CANCELED` | `SUM(is_cancelled) / COUNT(order_item_id)` |
| Discount Rate (weighted) | Discount as a share of gross sales | `SUM(discount_amount) / SUM(gross_sales)` |
| Discount Leakage | Money given away on lines that still lost money | `SUMX(FILTER(fact, is_negative_profit = 1), discount_amount)` |
| Negative-Margin Line % | Share of lines with profit < 0 | `SUM(is_negative_profit) / COUNT(order_item_id)` |
| Avg Order Value | Net sales per distinct order | `SUM(net_sales) / DISTINCTCOUNT(order_id)` |
| Units Sold | Quantity | `SUM(quantity)` |

### Data-quality definitions
* A row is **rejected** (silver.dq_rejects) if `order_item_id`, `order_id` or the order date is unparseable, or
  if it duplicates an `order_item_id` already kept.
* `is_amount_consistent` = `|sales - discount - order_item_total| <= 0.02` (informational flag).

## 4. Out of scope
Inventory levels, supplier data, and real-time ingestion: the source is a static CSV extract.

## 5. Assumptions & decisions
* SQL Server / T-SQL is the target (PostgreSQL would need `COPY`, `CREATE OR REPLACE`, and different date functions).
* Geography = **order destination** (`Market`, `Order Region`, `Order Country`, `Order State`, `Order City`).
  Customer home location stays in `dim_customers`.
* Beyond the original brief: an `audit` schema (ETL log), a `silver.dq_rejects` table and a `gold.dim_order_status`
  dimension (needed to slice fraud / cancellation).
* PII (password, e-mail, street, last name) is removed or masked in silver, so it never reaches gold or Power BI.

## 6. Notion project board

Copy the table below into a Notion page (Notion converts pasted Markdown tables to a database), or import
[`notion_project_board.csv`](notion_project_board.csv).

| Task Name | Phase/Sprint | Layer | Priority | Status | Deliverable | Acceptance Criteria |
|---|---|---|---|---|---|---|
| Profile source CSV | Sprint 0 | Source | High | Not started | `docs/data_profile.md` | 53 columns match, row count and encoding documented |
| Create database and schemas | Sprint 0 | Infra | High | Not started | `scripts/init_database.sql` | Script re-runs without error |
| Write business requirements | Sprint 1 | Docs | High | Not started | `docs/01_business_requirements.md` | 8 questions, KPI formulas agreed |
| Bronze DDL | Sprint 2 | Bronze | High | Not started | `ddl_bronze.sql` | 53 columns match CSV header |
| Bronze load procedure | Sprint 2 | Bronze | High | Not started | `proc_load_bronze.sql` | Row count equals CSV rows; errors logged |
| Architecture diagram | Sprint 2 | Docs | Medium | Not started | `02_architecture_diagram.png` | Shows source, 3 layers, BI |
| Silver DDL | Sprint 3 | Silver | High | Not started | `ddl_silver.sql` | Typed table, PK on order_item_id |
| Silver load procedure | Sprint 3 | Silver | High | Not started | `proc_load_silver.sql` | bronze = silver + rejects; no PII columns |
| Data lineage diagram | Sprint 3 | Docs | Medium | Not started | `03_data_lineage.png` | Every gold object traced to CSV |
| Gold star-schema views | Sprint 4 | Gold | High | Not started | `ddl_gold.sql` | All validation checks PASS |
| Star schema ERD | Sprint 4 | Docs | Medium | Not started | `04_star_schema_erd.png` | PK/FK, 1:N and grains shown |
| Power BI model and DAX | Sprint 5 | BI | High | Not started | `powerbi/*` | 15 measures tie to SQL totals |
| 3-page dashboard | Sprint 5 | BI | High | Not started | `supply_chain_analytics.pbix` | Answers Q1-Q8 |
| README and portfolio polish | Sprint 5 | Docs | Medium | Not started | `README.md` | A new user can run it in 30 minutes |
