"""Shared settings and helpers for the pull programs.

Every pull downloads its source into its own directory (skipping files already there) and writes the flat CSV
files that the Stata do-files read. All directories are set by hand in the block below and used as globals by the
pull programs. Keys (BEA_API_KEY, BLS_API_KEY, CENSUS_API_KEY, DATAWEB_API_KEY) and CONTACT_EMAIL (required by the
download.bls.gov and www.census.gov file servers) are read from the environment or from the .env file named in
ENV_FILE; key values are never printed.
"""
from __future__ import annotations

import os
import re
import time
from pathlib import Path

import requests

# =====================================================================================================================
# DIRECTORIES -- SET BY HAND BEFORE RUNNING
# Give every path in full (e.g. r"D:/tariff_chain/data/raw/qcew"). Directories are created if they do not exist.
# The Stata code expects them as <project>/data/raw/<name>, with <name> as in the comments below; keep that layout
# if the files are to be copied back to the Stata machine unchanged.
# A pull stops with an error if a directory it needs is left empty.
# =====================================================================================================================
ENV_FILE                = r""   # file: .env holding the API keys and CONTACT_EMAIL (may be left empty if they are
                                #   set in the environment instead)

BEA_GDP_DIR             = r""   # data/raw/bea_gdp              BEA GDP by industry (pull_bea_gdp)
BEA_IO_DIR              = r""   # data/raw/bea_io               BEA input-output tables, concordance (pull_bea_io)
QCEW_DIR                = r""   # data/raw/qcew                 BLS QCEW state area files (pull_qcew)
BLS_PRICES_DIR          = r""   # data/raw/bls_prices           BLS import and producer price indexes (pull_bls_prices)
CENSUS_REFERENCE_DIR    = r""   # data/raw/census_reference     concordances, HS10 weights, countries (pull_census_reference)
CENSUS_IMPORTS_DIR      = r""   # data/raw/census_imports       state imports, converted CSVs (pull_census_imports)
CENSUS_IMPORTS_JSON_DIR = r""   # data/raw/census_imports/json  state imports, raw API responses
CENSUS_EXPORTS_DIR      = r""   # data/raw/census_exports       state exports, converted CSVs (pull_census_exports)
CENSUS_EXPORTS_JSON_DIR = r""   # data/raw/census_exports/json  state exports, raw API responses
CENSUS_SHAPES_DIR       = r""   # data/raw/census_shapes        state boundary shapefile (pull_census_shapes)
RETALIATION_DIR         = r""   # data/raw/retaliation          the bundled decree documents; outputs are written here
                                #   too (pull_retaliation). Point it at this package's data/raw/retaliation, or at
                                #   a copy of that folder.
USITC_DIR               = r""   # data/raw/usitc                USITC DataWeb tariffs, converted files (pull_usitc)
USITC_RESPONSES_DIR     = r""   # data/raw/usitc/responses      USITC DataWeb raw responses

LOG_DIR                 = r""   # run_pulls.py --parallel only: one log file per pull (<pull>.log)

TARIFF_STATES_DIR       = r""   # seed_from_cache.py only: root of the earlier tariff_states project, whose
                                #   downloads are copied in. Not needed on a new machine.
# =====================================================================================================================

_DIR_NAMES = [n for n in list(globals()) if n.endswith("_DIR") or n == "ENV_FILE"]
for _n in _DIR_NAMES:  # empty -> None, otherwise a Path
    globals()[_n] = Path(globals()[_n]) if str(globals()[_n]).strip() else None


def ready(d: Path | None, create: bool = True) -> Path:
    """Return a directory from the block above, creating it; stop if it was left empty."""
    if d is None:
        unset = [n for n in _DIR_NAMES if globals()[n] is None and n not in ("ENV_FILE", "TARIFF_STATES_DIR")]
        raise SystemExit("A directory this pull needs is not set in code/pull/common.py. Unset: " + ", ".join(unset))
    if create:
        d.mkdir(parents=True, exist_ok=True)
    return d


STATES = [  # 50 states + DC: (FIPS, postal code)
    ("01", "AL"), ("02", "AK"), ("04", "AZ"), ("05", "AR"), ("06", "CA"), ("08", "CO"), ("09", "CT"),
    ("10", "DE"), ("11", "DC"), ("12", "FL"), ("13", "GA"), ("15", "HI"), ("16", "ID"), ("17", "IL"),
    ("18", "IN"), ("19", "IA"), ("20", "KS"), ("21", "KY"), ("22", "LA"), ("23", "ME"), ("24", "MD"),
    ("25", "MA"), ("26", "MI"), ("27", "MN"), ("28", "MS"), ("29", "MO"), ("30", "MT"), ("31", "NE"),
    ("32", "NV"), ("33", "NH"), ("34", "NJ"), ("35", "NM"), ("36", "NY"), ("37", "NC"), ("38", "ND"),
    ("39", "OH"), ("40", "OK"), ("41", "OR"), ("42", "PA"), ("44", "RI"), ("45", "SC"), ("46", "SD"),
    ("47", "TN"), ("48", "TX"), ("49", "UT"), ("50", "VT"), ("51", "VA"), ("53", "WA"), ("54", "WV"),
    ("55", "WI"), ("56", "WY")]

# The 23 BEA goods sectors and their NAICS-2022 components (QCEW industry codes)
SECTORS = {"111CA": ["111", "112"], "113FF": ["113", "114", "115"], "211": ["211"], "212": ["212"],
           "311FT": ["311", "312"], "313TT": ["313", "314"], "315AL": ["315", "316"], "321": ["321"],
           "322": ["322"], "323": ["323"], "324": ["324"], "325": ["325"], "326": ["326"], "327": ["327"],
           "331": ["331"], "332": ["332"], "333": ["333"], "334": ["334"], "335": ["335"],
           "3361MV": ["3361", "3362", "3363"], "3364OT": ["3364", "3365", "3366", "3369"], "337": ["337"],
           "339": ["339"]}

SESSION = requests.Session()


def load_env() -> None:
    f = ENV_FILE
    if f is None or not f.exists():
        return
    for line in f.read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if line.lower().startswith("export "):
            line = line[7:].strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k, v = k.strip().upper(), v.strip().strip('"').strip("'")
        if k and v and not os.environ.get(k):
            os.environ[k] = v


def key(name: str) -> str:
    load_env()
    v = os.environ.get(name)
    if not v:
        raise SystemExit(f"{name} is not set (environment or .env)")
    return v


def user_agent(contact: bool = False) -> str:
    if contact:
        return f"tariff-chain/1.0 (contact: {key('CONTACT_EMAIL')})"
    return "tariff-chain/1.0 (python-requests)"


def redact(text: str) -> str:
    for k in ("BLS_API_KEY", "CENSUS_API_KEY", "BEA_API_KEY", "DATAWEB_API_KEY"):
        v = os.environ.get(k)
        if v:
            text = text.replace(v, "***")
    return re.sub(r"(key|registrationkey|UserID)=[^&\s]+", r"\1=***", text)


def get(url: str, params: dict | None = None, contact: bool = False, timeout: int = 300,
        tries: int = 4, ok404: bool = False) -> bytes | None:
    """GET with retries. None for HTTP 204 (Census: no data) and, if ok404, for 404 (not released)."""
    for k in range(tries):
        try:
            r = SESSION.get(url, params=params, headers={"User-Agent": user_agent(contact)}, timeout=timeout)
            if r.status_code == 204 or (ok404 and r.status_code == 404):
                return None
            if r.status_code == 200:
                return r.content
            err = f"HTTP {r.status_code} for {redact(r.url)}: {redact(r.text[:200])}"
        except requests.exceptions.RequestException as e:
            err = redact(str(e))[:200]
        print(f"  attempt {k + 1} failed: {err}")
        time.sleep(15 * (k + 1))
    raise RuntimeError(err)
