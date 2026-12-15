"""Retaliatory tariffs on U.S. exports: line-level measures from the official decrees.

    python code/pull/pull_retaliation.py
Raw:    RETALIATION_DIR/   the decree documents, saved by hand from the issuing authorities (the sites
        do not serve automated requests reliably):
          China   State Council Tariff Commission annexes (gss.mof.gov.cn), PDF, with their pdftotext output
                  cn_*.txt: 2018 Lists 1-3 (List 3 at 2018 and 2019 rates), 2019 List 4A, 2025-02 and 2025-03 lists
          Canada  Canada Gazette SOR/2018-152 and SOR/2018-153 (ca_gazette_2018_152/153.html); Department of
                  Finance lists of 2025-03-04, 2025-03-13 and 2025-04-09 (canada_2025_03_04_list.html,
                  ca_2025_03_13.html, ca_2025_04_09.html)
          EU      Implementing Regulation (EU) 2018/886, Annex I (eu_2018_886_annexI.html, legislation.gov.uk)
          ITA     Foreign Retaliation Product Matrix, March 2022 (ita_matrix_2022.pdf; ita_raw.txt = pdftotext -raw):
                  India, Turkey and Russia rates, and China's Section 232 response lines (matrix total minus
                  Lists 1-4A in force on 2022-03-29)
Output: RETALIATION_DIR/retaliation_lines.csv   partner, line, start, end, rate, source
          one row per tariff line x measure; line = national tariff line (HS8 for China, HS8 for Canada, CN8 for
          the EU, HS6-10 in the matrix), 'ALL' for China's across-the-board 2025 rates; rate in percentage points,
          start/end the first and last day in force (end capped at 2026-10-31)
        RETALIATION_DIR/ita_matrix_lines.csv    hs6, line, partner, rate (every matrix record; the China
          lines define China's HS6 line universe)
This is the one pull that does more than download and convert: the decrees are PDF and HTML documents, so the
line tables are extracted here. All aggregation (daily -> monthly -> quarterly, HS6 averages) is in Stata.
"""
import re
import sys
from datetime import date
from pathlib import Path

import pandas as pd

from common import RETALIATION_DIR, ready

END = date(2026, 10, 31)
D = lambda s: date.fromisoformat(s)


# ----------------------------------------------------------------------------- parsers
def cn_rows(stem: str) -> pd.DataFrame:
    """(line index in text, row number, HS8 code) from a pdftotext'd annex."""
    t = (RETALIATION_DIR / f"{stem}.txt").read_text(encoding="utf8", errors="ignore").splitlines()
    out = []
    for i, l in enumerate(t):
        m = re.match(r"\s*(\d{1,4})\s+(\d{8})\b", l) or re.match(r"\s*()(\d{8})\b", l)
        if m:
            out.append((i, m.group(2)))
    return pd.DataFrame(out, columns=["pos", "hs8"]).drop_duplicates("hs8")


def cn_heads(stem: str) -> list[tuple[int, float]]:
    t = (RETALIATION_DIR / f"{stem}.txt").read_text(encoding="utf8", errors="ignore").splitlines()
    return [(i, float(re.search(r"(\d+(?:\.\d)?)%", l).group(1))) for i, l in enumerate(t)
            if re.fullmatch(r"\s*(\d+\s+)?(10|5|15|25|20)%\s*", l)]


def html_text(f: str, enc="utf8") -> str:
    h = (RETALIATION_DIR / f).read_bytes().decode(enc, errors="ignore")
    t = re.sub(r"<[^>]+>", "|", h).replace("&nbsp;", " ")
    return re.sub(r"\s+", " ", re.sub(r"\|\s*(\|\s*)+", "|", t))


def items(text: str) -> list[str]:
    return list(dict.fromkeys(re.findall(r"\b(\d{4})\.(\d{2})\.(\d{2})\b", text)))


# ----------------------------------------------------------------------------- measures
def measures() -> pd.DataFrame:
    M = []                                           # partner, code (national line), start, end, rate, source

    def add(partner, codes, start, end, rate, src):
        for c in codes:
            M.append((partner, c, start, end, rate, src))

    # --- China 2018-19
    l1 = cn_rows("cn_201806_P020180616034361843828").hs8
    l2 = cn_rows("cn_201808_P020180808696052416638").hs8
    l3_18 = [cn_rows(s).hs8 for s in ("cn_201808_P020180803711628159425", "cn_201808_P020180803711628507212",
                                       "cn_201808_P020180803711628844240", "cn_201808_P020180803711629144210")]
    l3_19 = [cn_rows(s).hs8 for s in ("cn_201905_P020190513719203602248", "cn_201905_P020190513719204287788",
                                       "cn_201905_P020190513719204715521", "cn_201905_P020190513719205123756")]
    auto = lambda codes, start, end, rate, src: (
        add("China", [c for c in codes if c[:2] != "87"], start, end, rate, src),
        add("China", [c for c in codes if c[:2] == "87"], start, min(end, D("2018-12-31")), rate, src + " (vehicles)"))
    auto(l1, D("2018-07-06"), END, 25, "CN List 1")
    auto(l2, D("2018-08-23"), END, 25, "CN List 2")
    for codes, r in zip(l3_18, (10, 10, 5, 5)):
        auto(codes, D("2018-09-24"), D("2019-05-31"), r, "CN List 3 (2018 rates)")
    for codes, r in zip(l3_19, (25, 20, 10, 5)):
        auto(codes, D("2019-06-01"), END, r, "CN List 3 (2019 rates)")
    a = cn_rows("cn_201908_P020190823604938915640")
    cut = next(i for i, r in cn_heads("cn_201908_P020190823604938915640") if r == 5)
    for part, r in ((a[a.pos < cut].hs8, 10), (a[a.pos > cut].hs8, 5)):
        add("China", part, D("2019-09-01"), D("2020-02-13"), r, "CN List 4A")
        add("China", part, D("2020-02-14"), END, r / 2, "CN List 4A (halved)")
    # --- China 2025
    add("China", cn_rows("cn_202502_P020250204464880131371").hs8, D("2025-02-10"), END, 15, "CN 2025-02 15%")
    add("China", cn_rows("cn_202502_P020250204464880423871").hs8, D("2025-02-10"), END, 10, "CN 2025-02 10%")
    add("China", cn_rows("cn_202503_P020250304305423071174").hs8, D("2025-03-10"), D("2025-11-09"), 15, "CN 2025-03 15%")
    add("China", cn_rows("cn_202503_P020250304305423284638").hs8, D("2025-03-10"), D("2025-11-09"), 10, "CN 2025-03 10%")
    for s, e, r in ((D("2025-04-10"), D("2025-04-11"), 84), (D("2025-04-12"), D("2025-05-13"), 125),
                    (D("2025-05-14"), END, 10)):
        M.append(("China", "ALL", s, e, r, "CN 2025 all goods"))

    # --- ITA matrix (2022): India, Turkey, Russia; China totals for validation and the 232 lines
    mx = ita_matrix()
    starts = {"India": (D("2019-06-16"), D("2023-09-05")), "Turkey": (D("2018-06-21"), END),
              "Russia": (D("2018-08-06"), END)}
    for p, (s, e) in starts.items():
        x = mx[mx.partner == p]
        for c, r in zip(x.line, x.rate):
            M.append((p, c, s, e, r, f"{p} (ITA matrix 2022)"))
    m = pd.DataFrame(M, columns=["partner", "line", "start", "end", "rate", "source"])
    # China 232 lines: ITA 2022 total minus Lists 1-4A in force on 2022-03-29
    on = m[(m.partner == "China") & (m.line != "ALL") & (m.start <= D("2022-03-29")) & (m.end >= D("2022-03-29"))]
    mine = on.groupby("line").rate.sum()
    cm = mx[mx.partner == "China"].set_index("line").rate
    resid = (cm - mine.reindex(cm.index).fillna(0)).round(1)
    l232 = resid[resid.isin([15.0, 25.0])]
    for c, r in l232.items():
        M.append(("China", c, D("2018-04-02"), END, r, "CN Section 232 response (matrix residual)"))
    agree = (resid.abs() < 0.6).mean()
    print(f"China vs ITA 2022 matrix: {len(cm):,} matrix lines; exact match {agree:.1%}; "
          f"232 lines recovered {len(l232)} (15%: {(l232 == 15).sum()}, 25%: {(l232 == 25).sum()}); "
          f"other residuals {((resid.abs() >= 0.6) & ~resid.isin([15.0, 25.0])).mean():.1%}")

    # --- Canada
    g152 = html_text("ca_gazette_2018_152.html", "latin-1")
    s1, s2 = g152.find("SCHEDULE 1|(Section 3)"), g152.find("SCHEDULE 2|(Section 4)")
    add("Canada", ["".join(x) for x in items(g152[s1:s2])], D("2018-07-01"), D("2019-05-19"), 10, "CA 2018 aluminum")
    add("Canada", ["".join(x) for x in items(g152[s2:])], D("2018-07-01"), D("2019-05-19"), 25, "CA 2018 steel")
    g153 = html_text("ca_gazette_2018_153.html", "latin-1")
    add("Canada", ["".join(x) for x in items(g153[g153.find("SCHEDULE"):])], D("2018-07-01"), D("2019-05-19"), 10,
        "CA 2018 other goods")
    c304 = ["".join(x) for x in items(html_text("canada_2025_03_04_list.html"))]
    add("Canada", c304, D("2025-03-04"), D("2025-08-31"), 25, "CA 2025-03-04")
    c313 = ["".join(x) for x in items(html_text("ca_2025_03_13.html"))]
    met = [c for c in c313 if c[:2] in ("72", "73", "76")]
    add("Canada", met, D("2025-03-13"), END, 25, "CA 2025-03-13 steel/aluminum")
    add("Canada", [c for c in c313 if c not in met], D("2025-03-13"), D("2025-08-31"), 25, "CA 2025-03-13 other")
    add("Canada", ["".join(x) for x in items(html_text("ca_2025_04_09.html"))], D("2025-04-09"), END, 25, "CA 2025-04-09 vehicles")

    # --- EU 2018
    t = html_text("eu_2018_886_annexI.html")
    for code, r in re.findall(r"\|(\d{4} \d{2} \d{2})\|(\d{1,2}) %", t):
        M.append(("EU", code.replace(" ", ""), D("2018-06-22"), D("2021-12-31"), float(r), "EU 2018/886 Annex I"))
    m = pd.DataFrame(M, columns=["partner", "line", "start", "end", "rate", "source"])
    print(m.groupby("source").line.nunique().to_string())
    return m, mx


def ita_matrix() -> pd.DataFrame:
    """ITA matrix from `pdftotext -raw` (records: code line, wrapped description, 'Country rate%')."""
    raw = RETALIATION_DIR / "ita_raw.txt"
    if not raw.exists():
        import subprocess
        subprocess.run(["pdftotext", "-raw", str(RETALIATION_DIR / "ita_matrix_2022.pdf"), str(raw)], check=True)
    t = raw.read_text(encoding="utf8", errors="ignore")
    rows = []
    for rec in re.split(r"(?m)^(?=\s*\d{6}\s+\d{6,10}\b)", t):
        m = re.match(r"\s*(\d{6})\s+(\d{6,10})\b", rec)
        r = re.search(r"\b(China|India|Russia|Turkey)\s+(\d+(?:\.\d+)?)%", rec)
        if m and r:
            rows.append((m.group(1), m.group(2), r.group(1), float(r.group(2))))
    return pd.DataFrame(rows, columns=["hs6", "line", "partner", "rate"]).drop_duplicates(["partner", "line"])


def main():
    ready(RETALIATION_DIR, create=False)
    if not RETALIATION_DIR.is_dir():
        raise SystemExit(f"RETALIATION_DIR does not exist: {RETALIATION_DIR}")
    m, mx = measures()
    m.to_csv(RETALIATION_DIR / "retaliation_lines.csv", index=False)
    mx.to_csv(RETALIATION_DIR / "ita_matrix_lines.csv", index=False)
    print(f"retaliation: {len(m):,} line measures; ITA matrix {len(mx):,} records")


if __name__ == "__main__":
    main()
