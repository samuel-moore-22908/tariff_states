"""USITC DataWeb: U.S. imports for consumption by HS6 x partner country x month, customs value and calculated
duties, January 2015 - August 2026.

    python code/pull/pull_usitc.py [--refresh]
Raw:    USITC_RESPONSES_DIR/{year}_{code}.json.gz   DataWeb runReport responses (needs DATAWEB_API_KEY)
        USITC_DIR/effective_tariffs_hs6.csv.gz      all responses as one table
Output: USITC_DIR/tariffs_{year}.csv                year, month, hs6, country, customs_value_usd, calc_duty_usd
        USITC_DIR/countries_dataweb.csv              the partner names DataWeb uses

Queried through POST /dataweb/api/v2/report2/runReport with CONS_CUSTOMS_VALUE and CONS_CALC_DUTY,
commodities at HTS 6-digit, countries broken out, monthly columns. Chapters are requested in batches within a
year; DataWeb declines a request whose result would be too large (dto null), so such a chapter is split into its
HS4 headings, and a heading into its HS6 subheadings. Each response is saved, gzipped; a rerun skips pieces
already there. Rows that are zero in both value and duty (year-to-date padding) are dropped.
"""
import csv
import gzip
import http.client
import json
import os
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import common
from common import key as _key, ready

# set in main() from USITC_DIR and USITC_RESPONSES_DIR (common.py)
DATA = RAW = OUT = OUT_HS6 = None


def set_paths():
    global DATA, RAW, OUT, OUT_HS6
    DATA = str(ready(common.USITC_DIR))
    RAW = str(ready(common.USITC_RESPONSES_DIR))
    OUT = os.path.join(DATA, "effective_tariffs_hs6.csv.gz")
    OUT_HS6 = os.path.join(DATA, "hs6_descriptions.csv")

API = "https://datawebws.usitc.gov/dataweb/api/v2/report2/runReport"
# (year, first month, last month); DataWeb returns one table per year
PERIODS = [(str(y), "01", "12") for y in range(2015, 2026)] + [("2026", "01", "08")]
CHAPTERS = [f"{c:02d}" for c in range(1, 100) if c != 77]   # 77 is reserved
# DataWeb answers 429 to a sustained burst and sends no rate-limit headers, so
# requests go one at a time with a pause, and a 429 waits minutes, not seconds.
WORKERS = 1
PAUSE = 2
TRIES = 8
# DataWeb accepted a 4,709-row report and declined a 6,346-row one.
BATCH_ROWS = 4000

TABS = {"Customs Value": "customs_value_usd", "Calculated Duties": "calc_duty_usd"}
MONTHS = {m: i for i, m in enumerate(
    ["january", "february", "march", "april", "may", "june", "july", "august",
     "september", "october", "november", "december"], 1)}
COLUMNS = ["year", "month", "hs6", "country",
           "customs_value_usd", "calc_duty_usd", "effective_rate"]


def api_key():
    return _key("DATAWEB_API_KEY")


def query(codes, granularity, by_country, period, data):
    """DataWeb runReport body: imports for consumption, HTS, the given codes."""
    year, first, last = period
    return {
        "savedQueryName": "", "savedQueryDesc": "", "isOwner": True, "runMonthly": False,
        "reportOptions": {"tradeType": "Import", "classificationSystem": "HTS"},
        "searchOptions": {
            "MiscGroup": {
                "districts": {"aggregation": "Aggregate District",
                              "districtGroups": {"userGroups": []}, "districts": [],
                              "districtsExpanded": [{"name": "All Districts", "value": "all"}],
                              "districtsSelectType": "all"},
                "importPrograms": {"aggregation": None, "importPrograms": [],
                                   "programsSelectType": "all"},
                "extImportPrograms": {"aggregation": "Aggregate CSC", "extImportPrograms": [],
                                      "extImportProgramsExpanded": [],
                                      "programsSelectType": "all"},
                "provisionCodes": {"aggregation": "Aggregate RPCODE",
                                   "provisionCodesSelectType": "all",
                                   "rateProvisionCodes": [],
                                   "rateProvisionCodesExpanded": []}},
            "commodities": {"aggregation": "Break Out Commodities", "codeDisplayFormat": "YES",
                            "commodities": codes, "commoditiesExpanded": [],
                            "commoditiesManual": ",".join(codes),
                            "commodityGroups": {"systemGroups": [], "userGroups": []},
                            "commoditySelectType": "list", "granularity": granularity,
                            "groupGranularity": None, "searchGranularity": None},
            "componentSettings": {"dataToReport": data, "scale": "1",
                                  "timeframeSelectType": "specificDateRange", "years": [],
                                  "startDate": f"{first}/{year}", "endDate": f"{last}/{year}",
                                  "startMonth": None, "endMonth": None,
                                  "yearsTimeline": "Monthly"},
            "countries": {"aggregation": "Break Out Countries" if by_country
                          else "Aggregate Countries",
                          "countries": [], "countriesSelectType": "all",
                          "countriesExpanded": [{"name": "All Countries", "value": "all"}],
                          "countryGroups": {"systemGroups": [], "userGroups": []}}},
        "sortingAndDataFormat": {
            "DataSort": {"columnOrder": [], "fullColumnOrder": [], "sortOrder": []},
            "reportCustomizations": {"exportCombineTables": False, "showAllSubtotal": True,
                                     "subtotalRecords": "", "totalRecords": "20000",
                                     "exportRawData": True}}}


def post(body, key):
    """Return the response's dto, or None when DataWeb declines the query."""
    req = urllib.request.Request(API, data=json.dumps(body).encode("utf-8"), method="POST",
                                 headers={"Content-Type": "application/json; charset=utf-8",
                                          "Authorization": "Bearer " + key})
    for attempt in range(1, TRIES + 1):
        time.sleep(PAUSE)
        try:
            with urllib.request.urlopen(req, timeout=600) as resp:
                dto = json.loads(resp.read().decode("utf-8"))["dto"]
            break
        except (urllib.error.URLError, http.client.HTTPException,
                TimeoutError, ConnectionError) as err:
            code = getattr(err, "code", 500)
            if attempt == TRIES or (code < 500 and code != 429):
                raise
            time.sleep((120 if code == 429 else 30) * attempt)
    if dto and dto["errors"]:
        raise RuntimeError(f"DataWeb rejected the query: {dto['errors']}")
    return dto


def rows(dto):
    """Yield (tab name, row values) for every data row of every table."""
    for table in dto["tables"]:
        for group in table["row_groups"]:
            labels = [c["queryResultLabel"] for c in group["columnInfo"]]
            for r in group["rowsNew"]:
                yield table["tableInfo"]["tabName"], dict(
                    zip(labels, (e["value"] for e in r["rowEntries"])))


def raw_path(year, code):
    return os.path.join(RAW, f"{year}_{code}.json.gz")


def split_path(year, code):
    return os.path.join(RAW, f"{year}_{code}.split.json")


def save(path, obj):
    tmp = path + ".part"
    with (gzip.open(tmp, "wt", encoding="utf-8") if path.endswith(".gz")
          else open(tmp, "w", encoding="utf-8")) as fh:
        json.dump(obj, fh)
    os.replace(tmp, path)


def fetch(period, code, key, refresh, log):
    """Fetch one code for one year, splitting it when DataWeb declines.

    Returns the leaf codes whose responses are in raw/.
    """
    year = period[0]
    if not refresh:
        if os.path.exists(raw_path(year, code)):
            return [code]
        if os.path.exists(split_path(year, code)):
            with open(split_path(year, code), encoding="utf-8") as fh:
                children = json.load(fh)
            return [leaf for c in children for leaf in fetch(period, c, key, refresh, log)]

    dto = post(query([code], "6", True, period,
                     ["CONS_CUSTOMS_VALUE", "CONS_CALC_DUTY"]), key)
    if dto is not None:
        save(raw_path(year, code), dto)
        log(f"{year} {code}: {sum(1 for _ in rows(dto)) // 2} rows")
        return [code]

    if len(code) >= 6:
        raise RuntimeError(f"DataWeb declined {year} {code} even at HS6")
    listing = post(query([code], str(len(code) + 2), False, period,
                         ["CONS_CUSTOMS_VALUE"]), key)
    children = sorted({r["hts"] for _, r in rows(listing)}) if listing else []
    if not children:
        raise RuntimeError(f"DataWeb declined {year} {code} and listed no subcodes")
    save(split_path(year, code), children)
    log(f"{year} {code}: too large, split into {len(children)} codes")
    return [leaf for c in children for leaf in fetch(period, c, key, refresh, log)]


def size(code):
    """Rows the code had in 2025, the yardstick for packing batches."""
    path = raw_path("2025", code)
    if not os.path.exists(path):
        return None
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        return sum(1 for _ in rows(json.load(fh))) // 2


def batch(period, codes, key, log):
    """Fetch several codes in one request and save one raw file per code.

    DataWeb's rate limit counts requests, so this is what makes a long pull
    feasible. A declined batch is halved; a declined single code is left to
    fetch(), which splits it.
    """
    dto = post(query(codes, "6", True, period,
                     ["CONS_CUSTOMS_VALUE", "CONS_CALC_DUTY"]), key)
    if dto is None:
        if len(codes) > 1:
            half = len(codes) // 2
            batch(period, codes[:half], key, log)
            batch(period, codes[half:], key, log)
        return
    total = sum(1 for _ in rows(dto))
    kept = 0
    for code in codes:
        part = {"tables": [
            {"tableInfo": t["tableInfo"], "row_groups": [
                {"columnInfo": g["columnInfo"], "rowsNew": [
                    r for r in g["rowsNew"]
                    if dict(zip((c["queryResultLabel"] for c in g["columnInfo"]),
                                (e["value"] for e in r["rowEntries"])))
                    ["hts"].startswith(code)]}
                for g in t["row_groups"]]}
            for t in dto["tables"]]}
        kept += sum(1 for _ in rows(part))
        save(raw_path(period[0], code), part)
    if kept != total:
        raise RuntimeError(f"{period[0]} {codes}: {total} rows received, {kept} assigned")
    log(f"{period[0]} {codes[0]}..{codes[-1]}: {len(codes)} codes, {total // 2} rows")


def prefetch(period, key, sizes, log):
    """Fill raw/ for one year in batches, leaving the rest to fetch()."""
    year = period[0]
    big = [c for c in CHAPTERS if os.path.exists(split_path("2025", c))]
    for code in big:                        # chapters too large in 2025: list headings
        if os.path.exists(raw_path(year, code)) or os.path.exists(split_path(year, code)):
            continue
        listing = post(query([code], "4", False, period, ["CONS_CUSTOMS_VALUE"]), key)
        children = sorted({r["hts"] for _, r in rows(listing)}) if listing else []
        if children:
            save(split_path(year, code), children)
            log(f"{year} {code}: split into {len(children)} codes")
    todo = []
    for code in CHAPTERS:
        if os.path.exists(split_path(year, code)):
            with open(split_path(year, code), encoding="utf-8") as fh:
                todo += json.load(fh)
        else:
            todo.append(code)
    todo = [c for c in todo if not os.path.exists(raw_path(year, c))
            and not os.path.exists(split_path(year, c))]
    group, load = [], 0
    for code in todo:
        if code not in sizes:
            sizes[code] = size(code)
        n = sizes[code] if sizes[code] is not None else 300
        if group and load + n > BATCH_ROWS:
            batch(period, group, key, log)
            group, load = [], 0
        group.append(code)
        load += n
    if group:
        batch(period, group, key, log)


def number(text):
    return int(text.replace(",", "")) if text not in ("", None) else 0


def split_years():
    """effective_tariffs_hs6.csv.gz -> one csv per year (the do-files read a year at a time)."""
    import pandas as pd
    files, names = {}, set()
    cols = ["year", "month", "hs6", "country", "customs_value_usd", "calc_duty_usd"]
    try:
        for ch in pd.read_csv(OUT, usecols=cols, dtype={"hs6": str, "country": str}, chunksize=2_000_000):
            names |= set(ch.country.unique())
            for y, part in ch.groupby("year"):
                new = y not in files
                if new:
                    files[y] = open(os.path.join(DATA, f"tariffs_{y}.csv"), "w", newline="", encoding="utf-8")
                part[cols].to_csv(files[y], index=False, header=new)
    finally:
        for fh in files.values():
            fh.close()
    pd.DataFrame({"country": sorted(names)}).to_csv(os.path.join(DATA, "countries_dataweb.csv"), index=False)
    print(f"split into {len(files)} yearly files; {len(names)} partner names")


def main():
    set_paths()
    refresh = "--refresh" in sys.argv[1:]
    if "--split-only" in sys.argv[1:]:
        return split_years()
    key = api_key()
    os.makedirs(RAW, exist_ok=True)
    os.makedirs(DATA, exist_ok=True)

    jobs = [(p, c) for p in PERIODS for c in CHAPTERS]
    print(f"{len(jobs)} chapter-years, {PERIODS[0][1]}/{PERIODS[0][0]} "
          f"to {PERIODS[-1][2]}/{PERIODS[-1][0]}")
    done = [0]

    def log(msg):
        print(f"[{done[0]}/{len(jobs)}] {msg}", flush=True)

    def run(job):
        leaves = fetch(*job, key, refresh, log)
        done[0] += 1
        return job, leaves

    if not refresh:
        sizes = {}
        for period in PERIODS:
            prefetch(period, key, sizes, log)

    with ThreadPoolExecutor(WORKERS) as pool:
        results = list(pool.map(run, jobs))

    # Each raw file holds every HS6 x country row of one code-year, so it is
    # written out on its own; only one file is held in memory at a time.
    desc = {}
    written = dropped = 0
    with gzip.open(OUT, "wt", encoding="utf-8", newline="") as out:
        w = csv.DictWriter(out, fieldnames=COLUMNS)
        w.writeheader()
        for (period, _), leaves in results:
            year = int(period[0])
            for leaf in leaves:
                with gzip.open(raw_path(period[0], leaf), "rt", encoding="utf-8") as fh:
                    dto = json.load(fh)
                # (month, hs6, country) -> {column: value}
                cells = {}
                for tab, r in rows(dto):
                    desc[r["hts"]] = r["description"].strip()
                    for label, value in r.items():
                        if label in MONTHS:
                            cell = cells.setdefault((MONTHS[label], r["hts"], r["country"]), {})
                            cell[TABS[tab]] = number(value)
                del dto
                for (month, hs6, country), cell in sorted(cells.items()):
                    value = cell.get("customs_value_usd", 0)
                    duty = cell.get("calc_duty_usd", 0)
                    if not value and not duty:          # year-to-date padding
                        dropped += 1
                        continue
                    w.writerow({"year": year, "month": month, "hs6": hs6, "country": country,
                                "customs_value_usd": value, "calc_duty_usd": duty,
                                "effective_rate": f"{duty / value:.6f}" if value else ""})
                    written += 1
    with open(OUT_HS6, "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["hs6", "hs6_desc"])
        w.writerows(sorted(desc.items()))
    print(f"wrote {written} rows to {OUT} ({dropped} all-zero rows dropped)")
    split_years()


if __name__ == "__main__":
    main()
