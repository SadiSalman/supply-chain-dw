# Supply Chain Data Warehouse & Analytics

An end-to-end **Medallion (Bronze > Silver > Gold)** data warehouse on **SQL Server (T-SQL)** with a **Power BI** star-schema
model, built on the [DataCo Smart Supply Chain](https://www.kaggle.com/datasets/shashwatwork/dataco-smart-supply-chain-for-big-data-analysis)
dataset (about 180k order line items, 53 columns).

## Executive summary

DataCo's operations, finance and risk teams work from raw ERP/CRM exports. This project turns that CSV into a governed model that answers
eight business questions about **delivery reliability, profitability under discounting, and order risk (fraud and cancellation)**.

| Layer | What it holds | Key guarantee |
|---|---|---|
| **Bronze** | 1:1 raw copy of the CSV, all text, plus audit columns | Nothing is lost or rejected for type reasons |
| **Silver** | Typed, de-duplicated, standardised, PII-safe `order_items` | `bronze rows = silver rows + rejects` is enforced |
| **Gold** | Star schema views: 1 fact and 6 dimensions | Zero orphan keys; totals reconcile to silver and bronze |

## Architecture

![Architecture](docs/02_architecture_diagram.png)

Data lineage: [docs/03_data_lineage.png](docs/03_data_lineage.png). Mermaid sources are in [`docs/diagrams/`](docs/diagrams).

## Star schema

![ERD](docs/04_star_schema_erd.png)

Grain: **one row per order line item**. `dim_date` plays two roles (order date active, ship date inactive).

## Repository layout

```text
supply-chain-dw/
├── datasets/                 # put DataCoSupplyChainDataset.csv here (git-ignored)
├── docs/                     # requirements, diagrams (png + mermaid source), column mapping, Notion board
├── scripts/
│   ├── init_database.sql     # DB + bronze/silver/gold/audit schemas
│   ├── bronze/               # ddl_bronze.sql, proc_load_bronze.sql
│   ├── silver/               # ddl_silver.sql, proc_load_silver.sql
│   ├── gold/                 # ddl_gold.sql  (views + validation queries)
│   └── python/               # profile, download, sample data, run_pipeline, lint, render diagrams
├── powerbi/                  # Power Query M, 27 DAX measures, model + 3-page wireframes
├── requirements.txt
└── README.md
```

## Quick start

**Prerequisites:** SQL Server 2016 SP1+ (Express/Developer is fine) or Azure SQL (BULK INSERT from a local file needs a
full SQL Server), SSMS or Azure Data Studio, Python 3.10+, Power BI Desktop.

```bash
git clone <your-repo-url> && cd supply-chain-dw
python -m venv .venv && source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

### 1. Get the data
Either download it from Kaggle manually into `datasets/`, or:
```bash
python scripts/python/download_dataset.py      # needs ~/.kaggle/kaggle.json
python scripts/python/profile_dataset.py       # checks the 53-column header, encoding, duplicates -> docs/data_profile.md
```
No Kaggle account yet? `python scripts/python/generate_sample_data.py` creates a **synthetic** file with the same layout for testing.
Do not publish numbers computed from it.

### 2. Build the warehouse (in SSMS, in this order)
1. `scripts/init_database.sql`
2. `scripts/bronze/ddl_bronze.sql`, then `scripts/bronze/proc_load_bronze.sql`
3. `scripts/silver/ddl_silver.sql`, then `scripts/silver/proc_load_silver.sql`
4. `scripts/gold/ddl_gold.sql` (the last result set is the validation table; every row must say `PASS`)

```sql
USE SupplyChainDW;
EXEC bronze.load_bronze @file_path = N'C:\data\DataCoSupplyChainDataset.csv';  -- path as seen by the SQL Server service
EXEC silver.load_silver;
```
Or do it all in one command:
```bash
python scripts/python/run_pipeline.py --server localhost --csv "C:\data\DataCoSupplyChainDataset.csv" --trusted
```

### 3. Build the dashboard
Follow [`powerbi/README.md`](powerbi/README.md): connect to the gold views, create the relationships, paste the DAX, lay out the 3 pages.

## Engineering standards
* **Idempotent** scripts: `CREATE OR ALTER`, `DROP ... IF EXISTS`, `TRUNCATE` before loads.
* **snake_case** everywhere; `dim_` and `fact_` prefixes; header comment block on every `.sql` file.
* **Observability:** `TRY...CATCH`, run duration, and a shared `audit.etl_log`.
* **Security:** password and street dropped, e-mail hashed, last name reduced to an initial in silver, so gold and Power BI never see PII.
* **Quality gates:** reconciliation in the silver proc and 17 checks at the bottom of `ddl_gold.sql`.

## Analytical questions and where to see them

| Question | Dashboard page |
|---|---|
| Q1 Late-delivery rate by shipping mode and region | Delivery Performance |
| Q2 High-volume, low-margin categories driven by discounting | Profitability & Risk |
| Q3 Fraud and cancellation rate by market, region, segment | Profitability & Risk |
| Q4-Q8 Lead-time variance, regional profit, category velocity, discount leakage, payment type | Pages 2 and 3 |

Full list and KPI formulas: [`docs/01_business_requirements.md`](docs/01_business_requirements.md).

## Key insights
_To fill in after you run the pipeline on the real dataset._ Suggested prompts: which shipping mode has the highest late rate
(compare First Class and Same Day against Standard Class), which categories sit bottom-right on the volume-vs-margin scatter, and which markets
show the highest fraud-plus-cancellation share.

## Dashboard showcase
| Executive Overview | Delivery Performance | Profitability & Risk |
|---|---|---|
| _screenshot: docs/img/page1.png_ | _screenshot: docs/img/page2.png_ | _screenshot: docs/img/page3.png_ |

## Known limitations
* The SQL was syntax-checked statically (`python scripts/python/lint_sql.py`), but needs a first run on your SQL Server. Report any issues.
* `.pbix` must be built in Power BI Desktop; this repo provides the full spec.
* View-generated surrogate keys in `dim_geography`, `dim_shipping` and `dim_order_status` can renumber when new combinations appear. Always refresh the full model.
* Dataset licence: see the Kaggle dataset page. The CSV is not redistributed here.
