"""BLS price indexes: import price indexes by NAICS (MXP, 'ei' survey) and producer price indexes (PPI) for the
NAICS components of the 23 BEA goods sectors, monthly 2014-2026.

    python code/pull/pull_bls_prices.py [--refresh]
Raw:    data/raw/bls_prices/ei.series               MXP series catalog (download.bls.gov; needs CONTACT_EMAIL)
        data/raw/bls_prices/api_*.json              BLS API v2 responses (needs BLS_API_KEY)
Output: data/raw/bls_prices/ei_series.csv           series_id, index_code, seasonal (catalog, trimmed)
        data/raw/bls_prices/prices_monthly.csv      series_id, year, month, value (M13 annual averages and
                                                    missing values ('-') dropped)
Series: MXP = every unadjusted import-by-NAICS series (index_code IZ) whose NAICS code is a sector component;
        PPI = PCU{n}--{n}-- industry indexes (6-character padded) for each component, and the farm-products
        commodity indexes WPU01 (crops, NAICS 111) and WPU013 (livestock, NAICS 112).
"""
import hashlib
import io
import json
import sys

import pandas as pd

from common import SECTORS, SESSION, get, key, raw_dir, redact

CATALOG = "https://download.bls.gov/pub/time.series/ei/ei.series"
API = "https://api.bls.gov/publicAPI/v2/timeseries/data/"
Y0, Y1 = 2014, 2026
COMPONENTS = sorted({n for ns in SECTORS.values() for n in ns})


def catalog(d, refresh):
    f = d / "ei.series"
    if refresh or not f.exists():
        f.write_bytes(get(CATALOG, contact=True))
    c = pd.read_csv(f, sep="\t", dtype=str)
    c.columns = [x.strip() for x in c.columns]
    c = c.apply(lambda s: s.str.strip())[["series_id", "index_code", "seasonal"]]
    c.to_csv(d / "ei_series.csv", index=False)
    return c


def series_ids(c):
    iz = c[(c.index_code == "IZ") & (c.seasonal == "U")].copy()
    iz["code"] = iz.series_id.str[5:].str.extract(r"^(\d+)", expand=False)
    mxp = sorted(iz[iz.code.isin(COMPONENTS)].series_id)
    ppi = [{"111": "WPU01", "112": "WPU013"}.get(n, f"PCU{n:-<6}{n:-<6}") for n in COMPONENTS]
    return mxp + ppi


def have(d):
    got = set()
    for f in d.glob("api_*.json"):
        for s in json.loads(f.read_bytes())["Results"]["series"]:
            if s.get("data"):
                got.add(s["seriesID"])
    return got


def main(refresh=False):
    d = raw_dir("bls_prices")
    ids = series_ids(catalog(d, refresh))
    todo = ids if refresh else [s for s in ids if s not in have(d)]
    for i in range(0, len(todo), 50):
        batch = todo[i:i + 50]
        payload = {"seriesid": batch, "startyear": str(Y0), "endyear": str(Y1), "registrationkey": key("BLS_API_KEY")}
        r = SESSION.post(API, json=payload, timeout=180)
        r.raise_for_status()
        h = hashlib.sha1(",".join(batch).encode()).hexdigest()[:10]
        (d / f"api_{h}.json").write_bytes(r.content)
        print(f"  pulled {len(batch)} series; messages: {redact(str(r.json().get('message', [])))[:200]}")
    rows = []
    for f in sorted(d.glob("api_*.json")):
        for s in json.loads(f.read_bytes())["Results"]["series"]:
            for o in s.get("data", []):
                p = o["period"]
                if not p.startswith("M") or p == "M13":
                    continue
                try:
                    v = float(str(o["value"]).replace(",", ""))
                except ValueError:
                    continue
                rows.append((s["seriesID"], int(o["year"]), int(p[1:]), v))
    x = pd.DataFrame(rows, columns=["series_id", "year", "month", "value"]).drop_duplicates(
        ["series_id", "year", "month"], keep="last")
    x = x[x.series_id.isin(ids)].sort_values(["series_id", "year", "month"])
    x.to_csv(d / "prices_monthly.csv", index=False)
    print(f"BLS prices: {x.series_id.nunique()} of {len(ids)} series, {len(x):,} observations")


if __name__ == "__main__":
    main("--refresh" in sys.argv)
