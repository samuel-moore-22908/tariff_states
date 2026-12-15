"""Census international trade API: exports by state (origin of movement) x HS6 x country x month,
January 2015 - October 2026.

    python code/pull/pull_census_exports.py [--refresh]
Raw:    CENSUS_EXPORTS_JSON_DIR/exports_{ST}_{YYYY}.json.gz   API responses (needs CENSUS_API_KEY)
Output: CENSUS_EXPORTS_DIR/exp_{ST}_{YYYY}.csv                 hs6, cty_code, val, ym
        (every row of the response: countries, country groupings and the all-country total '-')
"""
import gzip
import json
import sys
from concurrent.futures import ThreadPoolExecutor

import pandas as pd

from common import CENSUS_EXPORTS_DIR, CENSUS_EXPORTS_JSON_DIR, STATES, get, key, ready

API = "https://api.census.gov/data/timeseries/intltrade/exports/statehs"
LAST = "2026-10"


def main(refresh=False):
    d = ready(CENSUS_EXPORTS_DIR)
    ready(CENSUS_EXPORTS_JSON_DIR)

    def one(job):
        st, y = job
        f = CENSUS_EXPORTS_JSON_DIR / f"exports_{st}_{y}.json.gz"
        out = d / f"exp_{st}_{y}.csv"
        if refresh or not f.exists():
            last = LAST if y == int(LAST[:4]) else f"{y}-12"
            b = get(API, {"get": "E_COMMODITY,CTY_CODE,ALL_VAL_MO", "STATE": st, "COMM_LVL": "HS6",
                          "time": f"from {y}-01 to {last}", "key": key("CENSUS_API_KEY")}, timeout=600)
            f.write_bytes(gzip.compress(b or b"[]"))
        elif out.exists() and out.stat().st_mtime >= f.stat().st_mtime:
            return 0
        j = json.loads(gzip.decompress(f.read_bytes()) or b"[]")
        if len(j) < 2:
            return 0
        h = j[0]
        ix = [h.index(c) for c in ("E_COMMODITY", "CTY_CODE", "ALL_VAL_MO", "time")]
        x = pd.DataFrame([[r[k] for k in ix] for r in j[1:]], columns=["hs6", "cty_code", "val", "ym"])
        x.to_csv(out, index=False)
        return len(x)
    jobs = [(s, y) for y in range(2015, int(LAST[:4]) + 1) for _, s in STATES]
    with ThreadPoolExecutor(4) as ex:
        n = list(ex.map(one, jobs))
    print(f"exports: {len(jobs)} state-years, {sum(n):,} rows converted")


if __name__ == "__main__":
    main("--refresh" in sys.argv)
