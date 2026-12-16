"""Run the whole warehouse build against a SQL Server instance (optional helper).

Executes, in order: init_database -> bronze ddl/proc -> silver ddl/proc -> gold
ddl (incl. validation), then EXEC bronze.load_bronze, EXEC silver.load_silver and
prints the validation result set. Scripts are split on GO batch separators.

Requires: pip install pyodbc  +  Microsoft "ODBC Driver 18 for SQL Server".
The CSV path is read BY THE SQL SERVER SERVICE, so it must be visible to the server
(local instance: any local path; Docker: a path mounted into the container).

Usage:
    python scripts/python/run_pipeline.py --server localhost \
        --csv "C:\\data\\DataCoSupplyChainDataset.csv" [--user sa --password '...'] [--trusted]
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import pyodbc

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = [
    "scripts/init_database.sql",
    "scripts/bronze/ddl_bronze.sql",
    "scripts/bronze/proc_load_bronze.sql",
    "scripts/silver/ddl_silver.sql",
    "scripts/silver/proc_load_silver.sql",
    "scripts/gold/ddl_gold.sql",
]
GO_RE = re.compile(r"^\s*GO\s*$", re.IGNORECASE | re.MULTILINE)


def connect(args: argparse.Namespace) -> pyodbc.Connection:
    cs = (f"DRIVER={{{args.driver}}};SERVER={args.server};DATABASE=master;"
          "TrustServerCertificate=yes;")
    cs += "Trusted_Connection=yes;" if args.trusted else f"UID={args.user};PWD={args.password};"
    return pyodbc.connect(cs, autocommit=True)


def run_script(cur: pyodbc.Cursor, rel_path: str) -> None:
    print(f"\n=== {rel_path}")
    text = (ROOT / rel_path).read_text(encoding="utf-8")
    for batch in (b.strip() for b in GO_RE.split(text)):
        if not batch:
            continue
        cur.execute(batch)
        # drain messages / result sets so PRINT output & errors surface
        while True:
            if cur.description and rel_path.endswith("ddl_gold.sql"):
                for row in cur.fetchall():
                    print("   ", tuple(row))
            if not cur.nextset():
                break


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--server", default="localhost")
    ap.add_argument("--csv", required=True, help="CSV path as seen by the SQL Server service")
    ap.add_argument("--driver", default="ODBC Driver 18 for SQL Server")
    ap.add_argument("--user")
    ap.add_argument("--password")
    ap.add_argument("--trusted", action="store_true", help="Windows authentication")
    args = ap.parse_args()
    if not args.trusted and not (args.user and args.password):
        ap.error("provide --trusted or --user/--password")

    conn = connect(args)
    cur = conn.cursor()
    for rel in SCRIPTS[:-1]:
        run_script(cur, rel)

    print("\n=== EXEC bronze.load_bronze / silver.load_silver")
    cur.execute("USE SupplyChainDW;")
    cur.execute("EXEC bronze.load_bronze @file_path = ?;", args.csv)
    while cur.nextset():
        pass
    cur.execute("EXEC silver.load_silver;")
    while cur.nextset():
        pass

    run_script(cur, SCRIPTS[-1])  # gold views + validation (prints PASS/FAIL table)
    conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
