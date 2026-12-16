"""Download the DataCo Supply Chain dataset from Kaggle into datasets/.

Prerequisites (one-time):
  1. Create a Kaggle account and an API token (Account -> Settings -> API -> Create New Token).
  2. Save kaggle.json to ~/.kaggle/kaggle.json   (chmod 600 on Linux/macOS)
     or export KAGGLE_USERNAME / KAGGLE_KEY.
  3. pip install -r requirements.txt

Usage:  python scripts/python/download_dataset.py
Dataset: https://www.kaggle.com/datasets/shashwatwork/dataco-smart-supply-chain-for-big-data-analysis
"""
from __future__ import annotations

import sys
from pathlib import Path

DATASET = "shashwatwork/dataco-smart-supply-chain-for-big-data-analysis"
TARGET = Path(__file__).resolve().parents[2] / "datasets"
EXPECTED = "DataCoSupplyChainDataset.csv"


def main() -> int:
    try:
        from kaggle.api.kaggle_api_extended import KaggleApi
    except ImportError:
        print("kaggle package missing: pip install -r requirements.txt")
        return 1

    api = KaggleApi()
    try:
        api.authenticate()
    except Exception as exc:  # noqa: BLE001
        print(f"Kaggle authentication failed: {exc}\nSee the prerequisites in this file's docstring.")
        return 1

    TARGET.mkdir(parents=True, exist_ok=True)
    print(f"Downloading {DATASET} -> {TARGET} ...")
    api.dataset_download_files(DATASET, path=str(TARGET), unzip=True)

    if not (TARGET / EXPECTED).exists():
        print(f"Downloaded, but {EXPECTED} not found. Files: {[p.name for p in TARGET.iterdir()]}")
        print("Rename the main CSV to DataCoSupplyChainDataset.csv.")
        return 2
    print("Done. Next: python scripts/python/profile_dataset.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
