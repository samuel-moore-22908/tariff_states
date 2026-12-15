"""One-time seeding: copy raw files already downloaded by the earlier tariff_states project into data/raw/, under
the names the pull programs use, so that running the pulls converts them without downloading again.

    python code/pull/seed_from_cache.py C:/path/to/tariff_states
Afterwards run the pulls (run_pulls.py); each skips any download whose raw file is present.
"""
import re
import shutil
import sys
from pathlib import Path

from common import RAW, STATES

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
    cp(latest(r / "bea", "gdpbyind_va_q_2015_2026", "json"), RAW / "bea_gdp/gdpbyind_va_q.json")
    cp(r / "bea_detail/AllTablesIO.zip", RAW / "bea_io/AllTablesIO.zip")
    cp(latest(r / "bea", "BEA_NAICS_concordance", "xlsx"),
       RAW / "bea_io/BEA-Industry-and-Commodity-Codes-and-NAICS-Concordance.xlsx")
    # QCEW state area files
    n = 0
    for f in (r / "qcew").glob("*__*.csv"):
        stem = f.name.split("__")[0]
        if re.fullmatch(r"\d{4}(q[1-4]|a)_\d{2}000", stem) and latest(r / "qcew", stem, "csv") == f:
            cp(f, RAW / "qcew" / f"{stem}.csv")
            n += 1
    print(f"qcew: {n} files")
    # BLS: catalog and the two API batches the price-level stage used
    cp(r / "bls_ei/ei.series", RAW / "bls_prices/ei.series")
    for tag, h in (("mxp_bea23", "27e2a1c575"), ("ppi_bea23", "9b015379c4")):
        cp(latest(r / "bls", f"{tag}_b000_2014_2026_{h}", "json"), RAW / f"bls_prices/api_{h}.json")
    # USITC DataWeb responses and the combined table
    u = old / "event_studies/pull/usitc-tariffs-hs6"
    for f in (u / "raw").glob("*"):
        cp(f, RAW / "usitc/responses" / f.name)
    cp(u / "data/effective_tariffs_hs6.csv.gz", RAW / "usitc/effective_tariffs_hs6.csv.gz")
    # Census state imports (base years) and exports
    for _, st in STATES:
        for y in YEARS_IMP:
            for m in range(1, 13):
                ym = f"{y}-{m:02d}"
                cp(latest(r / "imports_hs6wgt", f"statehs_hs6wgt_{st}_{ym}", "json.gz"),
                   RAW / f"census_imports/json/imports_{st}_{ym}.json.gz")
        for y in range(2015, 2027):
            cp(latest(r / "exports_hs6", f"statehs_exp_hs6_{st}_{y}", "json.gz"),
               RAW / f"census_exports/json/exports_{st}_{y}.json.gz")
    # Census reference
    c = r / "concordance"
    for k in ("imp", "exp"):
        cp(latest(c, f"{k}concord22", "xlsx"), RAW / f"census_reference/{k}concord22.xlsx")
        cp(latest(c, f"hs10_{k}_US_2024", "json"), RAW / f"census_reference/hs10_{k}_2024.json")
    cp(old / "event_studies/pull/state-imports-hs6/data/countries.csv", RAW / "census_reference/countries.csv")
    # retaliation decrees
    for f in (r / "retaliation").glob("*"):
        cp(f, RAW / "retaliation" / f.name)
    print("seeded", RAW)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
