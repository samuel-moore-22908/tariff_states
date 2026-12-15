"""Census international trade API: general imports by state x HS6 x country x month, for the two base years
(2017, 2024). State of destination; detailed countries (SUMMARY_LVL=DET).

    python code/pull/pull_census_imports.py [--refresh]
Raw:    CENSUS_IMPORTS_JSON_DIR/imports_{ST}_{YYYY-MM}.json.gz   API responses (needs CENSUS_API_KEY)
Output: CENSUS_IMPORTS_DIR/imp_{ST}_{YYYY}.csv                   state_abbr, ym, hs6, cty_code, gen_val_mo
        (country rows only; the all-country total row '-' is left out)
"""
import gzip
import json
import sys
from concurrent.futures import ThreadPoolExecutor

import pandas as pd

from common import CENSUS_IMPORTS_DIR, CENSUS_IMPORTS_JSON_DIR, STATES, get, key, ready

API = "https://api.census.gov/data/timeseries/intltrade/imports/statehs"
YEARS = (2017, 2024)


def month(st, ym, d, refresh):
    f = CENSUS_IMPORTS_JSON_DIR / f"imports_{st}_{ym}.json.gz"
    if refresh or not f.exists():
        b = get(API, {"get": "I_COMMODITY,CTY_CODE,GEN_VAL_MO", "STATE": st, "COMM_LVL": "HS6",
                      "SUMMARY_LVL": "DET", "time": ym, "key": key("CENSUS_API_KEY")})
        f.write_bytes(gzip.compress(b or b"[]"))
    j = json.loads(gzip.decompress(f.read_bytes()) or b"[]")
    if len(j) < 2:
        return pd.DataFrame()
    x = pd.DataFrame(j[1:], columns=j[0])
    x = x.loc[:, ~x.columns.duplicated()]
    x = x[x.CTY_CODE != "-"]
    return pd.DataFrame({"state_abbr": st, "ym": ym, "hs6": x.I_COMMODITY, "cty_code": x.CTY_CODE,
                         "gen_val_mo": pd.to_numeric(x.GEN_VAL_MO, errors="coerce").fillna(0).astype("int64")})


def main(refresh=False):
    d = ready(CENSUS_IMPORTS_DIR)
    ready(CENSUS_IMPORTS_JSON_DIR)
    for y in YEARS:
        def one(st):
            x = pd.concat([month(st, f"{y}-{m:02d}", d, refresh) for m in range(1, 13)])
            x.to_csv(d / f"imp_{st}_{y}.csv", index=False)
            return len(x)
        with ThreadPoolExecutor(6) as ex:
            n = list(ex.map(one, [s for _, s in STATES]))
        print(f"imports {y}: {sum(n):,} state x HS6 x country x month rows")


if __name__ == "__main__":
    main("--refresh" in sys.argv)
