"""BEA GDP by Industry: national value added by industry, quarterly (SAAR).
Table 1 is current dollars ($ billions); Table 10 is real value added (chained 2017 dollars, $ billions).

    python code/pull/pull_bea_gdp.py [--refresh]
Raw:    data/raw/bea_gdp/gdpbyind_va_q.json, gdpbyind_rva_q.json   (API responses; need BEA_API_KEY)
Output: data/raw/bea_gdp/va_quarterly.csv           bea_code, year, quarter, va  (current dollars)
        data/raw/bea_gdp/rva_quarterly.csv          bea_code, year, quarter, rva (chained 2017 dollars)
"""
import json
import sys

import pandas as pd

from common import get, key, raw_dir

API = "https://apps.bea.gov/api/data"
YEARS = range(2015, 2027)


def pull(table, stem, col, refresh):
    d = raw_dir("bea_gdp")
    f = d / f"gdpbyind_{stem}_q.json"
    if refresh or not f.exists():
        p = {"method": "GetData", "DataSetName": "GDPbyIndustry", "TableID": table, "Frequency": "Q",
             "Year": ",".join(map(str, YEARS)), "Industry": "ALL", "ResultFormat": "JSON", "UserID": key("BEA_API_KEY")}
        f.write_bytes(get(API, p))
    j = json.loads(f.read_bytes())["BEAAPI"]
    res = j["Results"][0] if isinstance(j["Results"], list) else j["Results"]
    x = pd.DataFrame(res["Data"])
    x["quarter"] = x.Quarter.map({"I": 1, "II": 2, "III": 3, "IV": 4})
    x[col] = pd.to_numeric(x.DataValue.str.replace(",", ""), errors="coerce")
    x = x.rename(columns={"Industry": "bea_code", "Year": "year"})[["bea_code", "year", "quarter", col]]
    x.to_csv(d / f"{stem}_quarterly.csv", index=False)
    print(f"BEA {col}: {x.bea_code.nunique()} industries, {x.year.min()}-{x.year.max()}, {len(x):,} rows")


def main(refresh=False):
    pull("1", "va", "va", refresh)
    pull("10", "rva", "rva", refresh)


if __name__ == "__main__":
    main("--refresh" in sys.argv)
