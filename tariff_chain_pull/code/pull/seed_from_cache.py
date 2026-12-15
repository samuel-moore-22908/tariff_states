"""One-time seeding: copy raw files already downloaded by the earlier tariff_states project (TARIFF_STATES_DIR in
common.py) into the pull directories, under the names the pull programs use, so that running the pulls converts
them without downloading again. Only useful on the machine that holds that project.

    python code/pull/seed_from_cache.py
Afterwards run the pulls (run_pulls.py); each skips any download whose raw file is present.
"""
import re
import shutil
import sys
from pathlib import Path

from common import (BEA_GDP_DIR, BEA_IO_DIR, BLS_PRICES_DIR, CENSUS_EXPORTS_JSON_DIR, CENSUS_IMPORTS_JSON_DIR,
                    CENSUS_REFERENCE_DIR, QCEW_DIR, RETALIATION_DIR, STATES, TARIFF_STATES_DIR, USITC_DIR,
                    USITC_RESPONSES_DIR, ready)

YEARS_IMP = ("2017", "2024")


def latest(d: Path, prefix: str, ext: str):
    f = sorted(d.glob(f"{prefix}__*.{ext}"))
    return f[-1] if f else None


def cp(src, dst: Path):
    if src is None or not Path(src).exists():
        print(f"  missing source for {dst.name}")
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    if not dst.exists():
        shutil.copy2(src, dst)


def main(old: Path):
    r = old / "data/raw"
    cp(latest(r / "bea", "gdpbyind_va_q_2015_2026", "json"), ready(BEA_GDP_DIR) / "gdpbyind_va_q.json")
    cp(r / "bea_detail/AllTablesIO.zip", ready(BEA_IO_DIR) / "AllTablesIO.zip")
    cp(latest(r / "bea", "BEA_NAICS_concordance", "xlsx"),
       BEA_IO_DIR / "BEA-Industry-and-Commodity-Codes-and-NAICS-Concordance.xlsx")
    # QCEW state area files
    n = 0
    for f in (r / "qcew").glob("*__*.csv"):
        stem = f.name.split("__")[0]
        if re.fullmatch(r"\d{4}(q[1-4]|a)_\d{2}000", stem) and latest(r / "qcew", stem, "csv") == f:
            cp(f, ready(QCEW_DIR) / f"{stem}.csv")
            n += 1
    print(f"qcew: {n} files")
    # BLS: catalog and the two API batches the price-level stage used
    cp(r / "bls_ei/ei.series", ready(BLS_PRICES_DIR) / "ei.series")
    for tag, h in (("mxp_bea23", "27e2a1c575"), ("ppi_bea23", "9b015379c4")):
        cp(latest(r / "bls", f"{tag}_b000_2014_2026_{h}", "json"), BLS_PRICES_DIR / f"api_{h}.json")
    # USITC DataWeb responses and the combined table
    u = old / "event_studies/pull/usitc-tariffs-hs6"
    for f in (u / "raw").glob("*"):
        cp(f, ready(USITC_RESPONSES_DIR) / f.name)
    cp(u / "data/effective_tariffs_hs6.csv.gz", ready(USITC_DIR) / "effective_tariffs_hs6.csv.gz")
    # Census state imports (base years) and exports
    for _, st in STATES:
        for y in YEARS_IMP:
            for m in range(1, 13):
                ym = f"{y}-{m:02d}"
                cp(latest(r / "imports_hs6wgt", f"statehs_hs6wgt_{st}_{ym}", "json.gz"),
                   ready(CENSUS_IMPORTS_JSON_DIR) / f"imports_{st}_{ym}.json.gz")
        for y in range(2015, 2027):
            cp(latest(r / "exports_hs6", f"statehs_exp_hs6_{st}_{y}", "json.gz"),
               ready(CENSUS_EXPORTS_JSON_DIR) / f"exports_{st}_{y}.json.gz")
    # Census reference
    c = r / "concordance"
    for k in ("imp", "exp"):
        cp(latest(c, f"{k}concord22", "xlsx"), ready(CENSUS_REFERENCE_DIR) / f"{k}concord22.xlsx")
        cp(latest(c, f"hs10_{k}_US_2024", "json"), CENSUS_REFERENCE_DIR / f"hs10_{k}_2024.json")
    cp(old / "event_studies/pull/state-imports-hs6/data/countries.csv", ready(CENSUS_REFERENCE_DIR) / "countries.csv")
    # retaliation decrees
    for f in (r / "retaliation").glob("*"):
        cp(f, ready(RETALIATION_DIR) / f.name)
    print("seeded the pull directories")


if __name__ == "__main__":
    main(ready(TARIFF_STATES_DIR, create=False))
