"""Step 0 - profile datasets/DataCoSupplyChainDataset.csv before loading it.

Checks: file exists, encoding, 53-column header vs. expected schema, row count,
nulls, duplicate Order Item Id, duplicate Order Id (expected: many items/order),
date-format parse rate, and value domains of the key categorical columns.
Writes a markdown report to docs/data_profile.md.

Usage:
    python scripts/python/profile_dataset.py [path/to/DataCoSupplyChainDataset.csv]
"""
from __future__ import annotations

import sys
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
from schema import CSV_ENCODING, DATE_FORMAT, EXPECTED_COLUMNS, GRAIN_COLUMN  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CSV = ROOT / "datasets" / "DataCoSupplyChainDataset.csv"
REPORT = ROOT / "docs" / "data_profile.md"

DOMAIN_COLUMNS = [
    "Type", "Delivery Status", "Shipping Mode", "Market", "Order Status",
    "Customer Segment", "Late_delivery_risk", "Product Status",
]


def read_csv(path: Path) -> tuple[pd.DataFrame, str]:
    for enc in (CSV_ENCODING, "utf-8"):
        try:
            return pd.read_csv(path, encoding=enc, dtype=str, keep_default_na=False,
                               na_values=[""]), enc
        except UnicodeDecodeError:
            continue
    raise SystemExit("Could not decode file as ISO-8859-1 or UTF-8")


def main() -> int:
    csv_path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_CSV
    if not csv_path.exists():
        print(f"ERROR: {csv_path} not found.\n"
              "Download it from Kaggle (see README -> 'Get the data') or run\n"
              "  python scripts/python/generate_sample_data.py\n"
              "to create a synthetic stand-in.")
        return 1

    df, enc = read_csv(csv_path)
    lines: list[str] = [f"# Data profile - `{csv_path.name}`", ""]

    # 1. structure ------------------------------------------------------------
    missing = [c for c in EXPECTED_COLUMNS if c not in df.columns]
    extra = [c for c in df.columns if c not in EXPECTED_COLUMNS]
    in_order = list(df.columns) == EXPECTED_COLUMNS
    lines += [
        "## Structure", "",
        f"- Encoding read OK with: **{enc}**",
        f"- Rows: **{len(df):,}**   Columns: **{df.shape[1]}** (expected 53)",
        f"- Header matches expected schema: **{'YES' if not missing and not extra else 'NO'}**"
        f"; same column order: **{'YES' if in_order else 'NO'}**",
    ]
    if missing:
        lines.append(f"- MISSING columns: {missing}")
    if extra:
        lines.append(f"- UNEXPECTED columns: {extra}")
    if not in_order:
        lines.append("- BULK INSERT maps columns by POSITION - reorder/adjust ddl_bronze.sql "
                     "if the order differs.")

    # 2. grain & duplicates -----------------------------------------------------
    lines += ["", "## Grain & duplicates", ""]
    if GRAIN_COLUMN in df:
        dup_items = int(df[GRAIN_COLUMN].duplicated().sum())
        lines.append(f"- Duplicate `{GRAIN_COLUMN}` rows: **{dup_items:,}**")
        lines.append(f"- Null `{GRAIN_COLUMN}`: **{int(df[GRAIN_COLUMN].isna().sum()):,}**")
    if "Order Id" in df:
        lines.append(f"- Distinct `Order Id`: **{df['Order Id'].nunique():,}** "
                     "(several items per order is expected)")

    # 3. dates --------------------------------------------------------------------
    lines += ["", "## Dates", ""]
    for col in ("order date (DateOrders)", "shipping date (DateOrders)"):
        if col in df:
            parsed = pd.to_datetime(df[col], format=DATE_FORMAT, errors="coerce")
            bad = int(parsed.isna().sum() - df[col].isna().sum())
            lines.append(f"- `{col}`: min **{parsed.min()}**, max **{parsed.max()}**, "
                         f"unparseable with `{DATE_FORMAT}`: **{bad:,}**")

    # 4. nulls ----------------------------------------------------------------------
    nulls = df.isna().sum()
    nulls = nulls[nulls > 0].sort_values(ascending=False)
    lines += ["", "## Columns with nulls / empty values", ""]
    if nulls.empty:
        lines.append("None.")
    else:
        lines += ["| column | nulls | % |", "|---|---:|---:|"]
        lines += [f"| {c} | {n:,} | {n / len(df):.1%} |" for c, n in nulls.items()]

    # 5. domains ----------------------------------------------------------------------
    lines += ["", "## Value domains", ""]
    for col in DOMAIN_COLUMNS:
        if col in df:
            vc = df[col].value_counts(dropna=False).head(15)
            lines.append(f"**{col}** ({df[col].nunique(dropna=False)} distinct): "
                         + ", ".join(f"`{k}` ({v:,})" for k, v in vc.items()))
            lines.append("")

    # 6. PII ------------------------------------------------------------------------------
    lines += ["## PII columns", ""]
    for col in ("Customer Email", "Customer Password"):
        if col in df:
            top = df[col].value_counts().head(1)
            lines.append(f"- `{col}`: {df[col].nunique():,} distinct value(s); "
                         f"most common `{top.index[0] if len(top) else None}`")

    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    print(f"\nReport written to {REPORT}")
    return 0 if not missing and not extra else 2


if __name__ == "__main__":
    sys.exit(main())
