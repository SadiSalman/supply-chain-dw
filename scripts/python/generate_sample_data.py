"""Generate a SYNTHETIC stand-in for DataCoSupplyChainDataset.csv.

Purpose: let you smoke-test the whole Bronze -> Silver -> Gold pipeline (and the
Power BI model) without downloading the Kaggle file. The data is random: it has
the same 53 columns, encoding, date format, quoting and a few deliberate dirty
rows (duplicates, junk state, bad dates) - but NO business insight can be drawn
from it. Never publish numbers computed from this file.

Usage:
    python scripts/python/generate_sample_data.py [--rows 5000] [--out datasets/DataCoSupplyChainDataset_sample.csv]
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).parent))
from schema import CSV_ENCODING, EXPECTED_COLUMNS  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]

MARKETS = {
    "Europe": [("Western Europe", "Germany", "Berlin", "Berlin"), ("Southern Europe", "Spain", "Madrid", "Madrid")],
    "LATAM": [("South America", "Brasil", "Sao Paulo", "Sao Paulo"), ("Central America", "Mexico", "Jalisco", "Guadalajara")],
    "USCA": [("East of USA", "Estados Unidos", "New York", "New York City"), ("West of USA", "Estados Unidos", "California", "Los Angeles")],
    "Pacific Asia": [("Southeast Asia", "Indonesia", "Java", "Jakarta"), ("Eastern Asia", "China", "Shanghai", "Shanghai")],
    "Africa": [("West Africa", "Nigeria", "Lagos", "Lagos"), ("North Africa", "Egypt", "Cairo", "Cairo")],
}
CATEGORIES = [(17, "Cleats", 2, "Apparel"), (24, "Women's Apparel", 4, "Golf"),
              (46, "Fishing", 7, "Fan Shop"), (9, "Camping & Hiking", 3, "Fitness")]
PRODUCTS = [(1004, "Field & Stream Sportsman 16 Gun Fire Safe", 399.98), (365, "Perfect Fitness Perfect Rip Deck", 59.99),
            (502, "Nike Men's Dri-FIT Victory Golf Polo", 50.0), (627, "Under Armour Girls' Toddler Spine Surge", 31.99),
            (191, "Nike Men's Free 5.0+ Running Shoe", 99.99)]
SHIP = {"Standard Class": 4, "Second Class": 2, "First Class": 1, "Same Day": 0}
STATUS = ["COMPLETE"] * 10 + ["CLOSED"] * 4 + ["PENDING"] * 3 + ["PENDING_PAYMENT"] * 3 + \
         ["PROCESSING"] * 2 + ["CANCELED", "SUSPECTED_FRAUD", "ON_HOLD", "PAYMENT_REVIEW"]


def build(rows: int, seed: int = 7) -> pd.DataFrame:
    rng = np.random.default_rng(seed)
    out = []
    order_id = 1000
    item_id = 1
    while len(out) < rows:
        order_id += 1
        market = rng.choice(list(MARKETS))
        region, country, state, city = MARKETS[market][rng.integers(len(MARKETS[market]))]
        cust = int(rng.integers(1, max(rows // 4, 50)))
        odate = pd.Timestamp("2015-01-01") + pd.Timedelta(minutes=int(rng.integers(0, 3 * 365 * 24 * 60)))
        mode = rng.choice(list(SHIP))
        sched = SHIP[mode] if SHIP[mode] else 0
        real = max(0, sched + int(rng.choice([-1, 0, 0, 1, 2, 3])))
        status = rng.choice(STATUS)
        if status == "CANCELED":
            dstatus = "Shipping canceled"
        elif real > sched:
            dstatus = "Late delivery"
        elif real < sched:
            dstatus = "Advance shipping"
        else:
            dstatus = "Shipping on time"
        for _ in range(int(rng.integers(1, 4))):
            cat = CATEGORIES[rng.integers(len(CATEGORIES))]
            prod = PRODUCTS[rng.integers(len(PRODUCTS))]
            qty = int(rng.integers(1, 6))
            rate = float(rng.choice([0, 0.02, 0.05, 0.1, 0.15, 0.2, 0.25]))
            sales = round(prod[2] * qty, 2)
            disc = round(sales * rate, 2)
            total = round(sales - disc, 2)
            profit = round(total * float(rng.normal(0.1, 0.25)), 2)
            out.append({
                "Type": rng.choice(["DEBIT", "TRANSFER", "CASH", "PAYMENT"]),
                "Days for shipping (real)": real, "Days for shipment (scheduled)": sched,
                "Benefit per order": profit, "Sales per customer": total,
                "Delivery Status": dstatus, "Late_delivery_risk": int(real > sched),
                "Category Id": cat[0], "Category Name": cat[1],
                "Customer City": city, "Customer Country": "EE. UU." if market == "USCA" else "Puerto Rico",
                "Customer Email": "XXXXXXXXX", "Customer Fname": rng.choice(["Mary", "Ana", "John", "Li"]),
                "Customer Id": cust, "Customer Lname": rng.choice(["Smith", "Perez", "Wong", "Okafor"]),
                "Customer Password": "XXXXXXXXX",
                "Customer Segment": rng.choice(["Consumer", "Corporate", "Home Office"]),
                "Customer State": state, "Customer Street": f"{int(rng.integers(1, 9999))} Main St",
                "Customer Zipcode": int(rng.integers(10000, 99999)),
                "Department Id": cat[2], "Department Name": cat[3],
                "Latitude": round(float(rng.uniform(-40, 60)), 6), "Longitude": round(float(rng.uniform(-120, 140)), 6),
                "Market": market, "Order City": city, "Order Country": country,
                "Order Customer Id": cust, "order date (DateOrders)": f"{odate.month}/{odate.day}/{odate.year} {odate.hour}:{odate.minute:02d}",
                "Order Id": order_id, "Order Item Cardprod Id": prod[0],
                "Order Item Discount": disc, "Order Item Discount Rate": rate,
                "Order Item Id": item_id, "Order Item Product Price": prod[2],
                "Order Item Profit Ratio": round(profit / total, 4) if total else 0,
                "Order Item Quantity": qty, "Sales": sales, "Order Item Total": total,
                "Order Profit Per Order": profit, "Order Region": region, "Order State": state,
                "Order Status": status, "Order Zipcode": "", "Product Card Id": prod[0],
                "Product Category Id": cat[0], "Product Description": "", "Product Image": f"http://images.example/{prod[0]}.jpg",
                "Product Name": prod[1], "Product Price": prod[2], "Product Status": 0,
                "shipping date (DateOrders)": f"{(odate + pd.Timedelta(days=real)).month}/{(odate + pd.Timedelta(days=real)).day}/{(odate + pd.Timedelta(days=real)).year} {odate.hour}:{odate.minute:02d}",
                "Shipping Mode": mode,
            })
            item_id += 1
    df = pd.DataFrame(out[:rows], columns=EXPECTED_COLUMNS)

    # --- deliberate dirt so the silver layer has something to reject/fix -------
    if rows >= 100:
        df = df.astype(str)                                              # text, like a raw CSV
        df.loc[5, "Customer State"] = "95758"                           # numeric junk
        df.loc[10, "order date (DateOrders)"] = "not a date"             # bad date -> reject
        df.loc[20, "Order Item Id"] = ""                                 # missing grain -> reject
        df = pd.concat([df, df.iloc[[30]]], ignore_index=True)           # duplicate grain -> reject
    return df


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rows", type=int, default=5000)
    ap.add_argument("--out", default=str(ROOT / "datasets" / "DataCoSupplyChainDataset_sample.csv"))
    args = ap.parse_args()
    df = build(args.rows)
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(args.out, index=False, encoding=CSV_ENCODING)
    print(f"Wrote {len(df):,} synthetic rows x {df.shape[1]} cols -> {args.out}")


if __name__ == "__main__":
    main()
