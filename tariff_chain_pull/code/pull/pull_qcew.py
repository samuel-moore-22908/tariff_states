"""BLS Quarterly Census of Employment and Wages, state area files (open-data CSV API).

    python code/pull/pull_qcew.py [--refresh]
Raw/output: data/raw/qcew/{year}q{quarter}_{fips}000.csv   quarterly, 2015Q1-2026Q2
            data/raw/qcew/{year}a_{fips}000.csv            annual averages, 2014-2025
The files are the published CSVs, unchanged (one row per ownership x industry x aggregation level).
"""
import sys
from concurrent.futures import ThreadPoolExecutor

from common import STATES, get, raw_dir

API = "https://data.bls.gov/cew/data/api"
LAST_Q = 20262


def main(refresh=False):
    d = raw_dir("qcew")
    jobs = [(f"{y}q{q}_{f}000.csv", f"{API}/{y}/{q}/area/{f}000.csv") for y in range(2015, 2027)
            for q in (1, 2, 3, 4) for f, _ in STATES if y * 10 + q <= LAST_Q]
    jobs += [(f"{y}a_{f}000.csv", f"{API}/{y}/a/area/{f}000.csv") for y in range(2014, 2026) for f, _ in STATES]

    def one(j):
        name, url = j
        if (d / name).exists() and not refresh:
            return "have"
        b = get(url, ok404=True)
        if b is None:
            return "not released"
        (d / name).write_bytes(b)
        return "pulled"
    with ThreadPoolExecutor(4) as ex:
        res = list(ex.map(one, jobs))
    print({k: res.count(k) for k in set(res)})


if __name__ == "__main__":
    main("--refresh" in sys.argv)
