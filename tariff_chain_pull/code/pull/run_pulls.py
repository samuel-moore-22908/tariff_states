"""Run every pull in turn (each skips downloads already on disk).

    python code/pull/run_pulls.py [--refresh]
"""
import sys

import pull_bea_gdp, pull_bea_io, pull_bls_prices, pull_census_exports, pull_census_imports, \
    pull_census_reference, pull_census_shapes, pull_qcew, pull_retaliation, pull_usitc

if __name__ == "__main__":
    refresh = "--refresh" in sys.argv
    for m in (pull_bea_gdp, pull_bea_io, pull_qcew, pull_bls_prices, pull_census_reference, pull_census_imports,
              pull_census_exports, pull_census_shapes, pull_retaliation):
        print(f"== {m.__name__}")
        m.main(refresh) if m is not pull_retaliation else m.main()
    print("== pull_usitc")
    sys.argv = [sys.argv[0]] + (["--refresh"] if refresh else [])
    pull_usitc.main()
