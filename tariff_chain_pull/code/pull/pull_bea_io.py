"""BEA input-output accounts: 2017 detailed Use table (before redefinitions, producer prices), and BEA's
industry-NAICS concordance.

    python code/pull/pull_bea_io.py [--refresh]
Raw:    data/raw/bea_io/AllTablesIO.zip, BEA-Industry-and-Commodity-Codes-and-NAICS-Concordance.xlsx
Output: data/raw/bea_io/use_2017_detail.csv         the '2017' sheet of IOUse_Before_Redefinitions_PRO_2017_Detail.xlsx,
                                                    cell by cell (no header; rows 5-6 hold the column labels and codes)
        data/raw/bea_io/bea_naics_concordance.csv   summary code, NAICS 2017 code (columns Summary and
                                                    Related 2017 NAICS Codes)
"""
import io
import sys
import zipfile

import pandas as pd

from common import get, raw_dir

IO_URL = "https://apps.bea.gov/industry/iTables%20Static%20Files/AllTablesIO.zip"
CONC_URL = ("https://www.bea.gov/sites/default/files/2023-10/"
            "BEA-Industry-and-Commodity-Codes-and-NAICS-Concordance.xlsx")
USE = "IOUse_Before_Redefinitions_PRO_2017_Detail.xlsx"


def main(refresh=False):
    d = raw_dir("bea_io")
    z, c = d / "AllTablesIO.zip", d / "BEA-Industry-and-Commodity-Codes-and-NAICS-Concordance.xlsx"
    for f, url in ((z, IO_URL), (c, CONC_URL)):
        if refresh or not f.exists():
            f.write_bytes(get(url, timeout=600))
    raw = pd.read_excel(zipfile.ZipFile(z).open(USE), sheet_name="2017", header=None, dtype=str)
    raw.to_csv(d / "use_2017_detail.csv", index=False, header=False)
    x = pd.read_excel(c, header=4, dtype=str).iloc[:, [2, 11]]
    x.columns = ["bea_code", "naics17"]
    x.dropna().to_csv(d / "bea_naics_concordance.csv", index=False)
    print(f"Use table 2017: {raw.shape[0]} x {raw.shape[1]} cells; concordance {len(x.dropna()):,} rows")


if __name__ == "__main__":
    main("--refresh" in sys.argv)
