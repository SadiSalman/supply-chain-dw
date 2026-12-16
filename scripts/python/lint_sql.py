"""Static T-SQL syntax check for every .sql file in scripts/ (no database needed).

Splits each file on GO batch separators and parses every batch with sqlglot's
T-SQL dialect. This catches typos and unbalanced parentheses in CI, but it is
NOT a substitute for running the scripts on SQL Server.

Usage:  python scripts/python/lint_sql.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

import logging

import sqlglot
from sqlglot.errors import ParseError

logging.getLogger("sqlglot").setLevel(logging.ERROR)  # PRINT/TRY-CATCH fall back to 'Command' (fine)

ROOT = Path(__file__).resolve().parents[2]
GO_RE = re.compile(r"^\s*GO\s*$", re.IGNORECASE | re.MULTILINE)


def split_batches(text: str) -> list[str]:
    return [b.strip() for b in GO_RE.split(text) if b.strip()]


def main() -> int:
    failures = 0
    files = sorted((ROOT / "scripts").rglob("*.sql"))
    for path in files:
        for i, batch in enumerate(split_batches(path.read_text(encoding="utf-8")), 1):
            try:
                sqlglot.parse(batch, read="tsql")
            except ParseError as exc:
                failures += 1
                print(f"FAIL {path.relative_to(ROOT)} batch {i}: {str(exc)[:300]}")
    print(f"Checked {len(files)} files, {failures} failing batch(es).")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
