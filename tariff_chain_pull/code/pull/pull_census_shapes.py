"""State boundaries for the maps: Census cartographic boundary file, 1:20,000,000, 2023.

    python code/pull/pull_census_shapes.py [--refresh]
Raw:    CENSUS_SHAPES_DIR/cb_2023_us_state_20m.zip   (www2.census.gov; needs CONTACT_EMAIL)
Output: CENSUS_SHAPES_DIR/cb_2023_us_state_20m.{shp,shx,dbf,prj}   unzipped for Stata's spshape2dta
"""
import sys
import zipfile

from common import CENSUS_SHAPES_DIR, get, ready

URL = "https://www2.census.gov/geo/tiger/GENZ2023/shp/cb_2023_us_state_20m.zip"


def main(refresh=False):
    d = ready(CENSUS_SHAPES_DIR)
    z = d / "cb_2023_us_state_20m.zip"
    if refresh or not z.exists():
        z.write_bytes(get(URL, contact=True))
    with zipfile.ZipFile(z) as f:
        for n in f.namelist():
            if n.endswith((".shp", ".shx", ".dbf", ".prj")):
                (d / n).write_bytes(f.read(n))
    print("state boundaries:", sorted(p.name for p in d.glob("cb_2023_us_state_20m.*")))


if __name__ == "__main__":
    main("--refresh" in sys.argv)
