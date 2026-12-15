"""Shared paths and helpers for the pull programs.

Every pull downloads its source into data/raw/<source>/ (skipping files already there) and writes the
flat CSV files that the Stata do-files read. Keys (BEA_API_KEY, BLS_API_KEY, CENSUS_API_KEY,
DATAWEB_API_KEY) and CONTACT_EMAIL (required by download.bls.gov and www.census.gov file servers) are read
from the environment or from a .env file at the repository root; key values are never printed.
"""
from __future__ import annotations

import os
import re
import time
from pathlib import Path

import requests

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "data" / "raw"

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
    f = ROOT / ".env"
    if not f.exists():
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


def raw_dir(source: str) -> Path:
    d = RAW / source
    d.mkdir(parents=True, exist_ok=True)
    return d
