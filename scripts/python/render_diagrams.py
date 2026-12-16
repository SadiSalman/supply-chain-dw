"""Render docs/diagrams/*.mmd (Mermaid) to docs/*.png using the Mermaid CLI.

Prerequisite:  npm install -g @mermaid-js/mermaid-cli     (provides `mmdc`)
Usage:         python scripts/python/render_diagrams.py
"""
from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "docs" / "diagrams"
OUT = ROOT / "docs"


def main() -> int:
    mmdc = shutil.which("mmdc")
    if not mmdc:
        print("mmdc not found. Install: npm install -g @mermaid-js/mermaid-cli")
        return 1

    # --no-sandbox keeps headless Chromium working in containers / CI
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as cfg:
        json.dump({"args": ["--no-sandbox", "--disable-setuid-sandbox"]}, cfg)
        puppeteer_cfg = cfg.name

    rc = 0
    for mmd in sorted(SRC.glob("*.mmd")):
        png = OUT / f"{mmd.stem}.png"
        cmd = [mmdc, "-i", str(mmd), "-o", str(png), "-p", puppeteer_cfg,
               "-b", "white", "-s", "2", "-w", "1800"]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode:
            rc = 1
            print(f"FAIL {mmd.name}: {res.stderr.strip()[:500]}")
        else:
            print(f"OK   {png.relative_to(ROOT)}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
