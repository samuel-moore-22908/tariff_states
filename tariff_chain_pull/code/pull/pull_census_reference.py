"""Census reference files: HS10 / Schedule B -> NAICS concordances (2022), 2024 national HS10 imports and exports
(the concordance weights), and the Census country code list.

    python code/pull/pull_census_reference.py [--refresh]
Raw:    data/raw/census_reference/impconcord22.xlsx, expconcord22.xlsx   (www.census.gov; needs CONTACT_EMAIL)
        data/raw/census_reference/hs10_imp_2024.json, hs10_exp_2024.json  (API; needs CENSUS_API_KEY)
        data/raw/census_reference/countries_{YYYY}.json                   (API country lists, 2015-2026)
Output: data/raw/census_reference/impconcord22.csv, expconcord22.csv      commodity, naics (file order kept)
        data/raw/census_reference/hs10_imp_2024.csv, hs10_exp_2024.csv    commodity, value (USD)
        data/raw/census_reference/countries.csv                           cty_code, cty_name (latest name)
"""
import json
import sys

import pandas as pd

from common import get, key, raw_dir

CONC = "https://www.census.gov/foreign-trade/reference/codes/concordance/{}concord22.xlsx"
API = "https://api.census.gov/data/timeseries/intltrade"


def main(refresh=False):
    d = raw_dir("census_reference")
    for k in ("imp", "exp"):
        f = d / f"{k}concord22.xlsx"
        if refresh or not f.exists():
            f.write_bytes(get(CONC.format(k), contact=True))
        c = pd.read_excel(f, dtype=str, usecols=["commodity", "naics"])
        c.to_csv(d / f"{k}concord22.csv", index=False)
        f = d / f"hs10_{k}_2024.json"
        code, val, path = (("I_COMMODITY", "CON_VAL_YR", "imports/hs") if k == "imp" else
                           ("E_COMMODITY", "ALL_VAL_YR", "exports/hs"))
        if refresh or not f.exists():
            f.write_bytes(get(f"{API}/{path}", {"get": f"{code},{val}", "COMM_LVL": "HS10", "CTY_CODE": "-",
                                                "time": "2024-12", "key": key("CENSUS_API_KEY")}))
        j = json.loads(f.read_bytes())
        x = pd.DataFrame(j[1:], columns=j[0])
        x = x.loc[:, ~x.columns.duplicated()].rename(columns={code: "commodity", val: "value"})
        x[["commodity", "value"]].to_csv(d / f"hs10_{k}_2024.csv", index=False)
        print(f"{k}: concordance {len(c):,} codes; 2024 HS10 trade {len(x):,} codes")
    if (d / "countries.csv").exists() and not refresh:
        return
    cty = {}
    for y in range(2015, 2027):
        f = d / f"countries_{y}.json"
        if refresh or not f.exists():
            last = "2026-08" if y == 2026 else f"{y}-12"
            f.write_bytes(get(f"{API}/imports/hs", {"get": "CTY_CODE,CTY_NAME", "I_COMMODITY": "-",
                                                    "SUMMARY_LVL": "DET", "time": f"from {y}-01 to {last}",
                                                    "key": key("CENSUS_API_KEY")}) or b"[]")
        j = json.loads(f.read_bytes())
        for r in j[1:]:
            r = dict(zip(j[0], r))
            if r["CTY_CODE"] != "-":
                cty[r["CTY_CODE"]] = r["CTY_NAME"].strip()        # later years overwrite names
    pd.DataFrame(sorted(cty.items()), columns=["cty_code", "cty_name"]).to_csv(d / "countries.csv", index=False)
    print(f"countries: {len(cty)}")


if __name__ == "__main__":
    main("--refresh" in sys.argv)
