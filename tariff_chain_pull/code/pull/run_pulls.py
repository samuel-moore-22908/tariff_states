"""Run every pull (each skips downloads already on disk).

    python code/pull/run_pulls.py [--refresh] [--parallel]

Default: the pulls run one after another, with their output on the console.

--parallel: the pulls run in one lane per data provider, and the lanes run at the same time. Within a lane the
pulls run in turn, because they share a server and an API key, and several of them already make concurrent
requests (Census imports and exports use 6 threads each). Running every pull against the same server at once
would invite throttling. The pulls do not depend on each other's output, so neither the order nor the lanes affect
the result. Each pull's output goes to LOG_DIR/<pull>.log (LOG_DIR is set in common.py); the console shows when
each pull starts and ends. A failed pull does not stop the others; the exit code is 1 if any pull failed.
"""
from __future__ import annotations

import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from common import LOG_DIR, ready

HERE = Path(__file__).resolve().parent

# one lane per provider; the slowest pulls (Census exports, USITC) sit in different lanes
LANES = {
    "census": ["pull_census_reference", "pull_census_imports", "pull_census_exports", "pull_census_shapes"],
    "bls": ["pull_qcew", "pull_bls_prices"],
    "bea": ["pull_bea_gdp", "pull_bea_io"],
    "usitc": ["pull_usitc"],
    "retaliation": ["pull_retaliation"],
}
ORDER = ["pull_bea_gdp", "pull_bea_io", "pull_qcew", "pull_bls_prices", "pull_census_reference",
         "pull_census_imports", "pull_census_exports", "pull_census_shapes", "pull_retaliation", "pull_usitc"]


def run(name: str, refresh: bool, log: Path | None = None) -> int:
    cmd = [sys.executable, str(HERE / f"{name}.py")] + (["--refresh"] if refresh else [])
    if log is None:
        return subprocess.run(cmd, cwd=HERE).returncode
    with open(log, "w", encoding="utf-8") as fh:
        return subprocess.run(cmd, cwd=HERE, stdout=fh, stderr=subprocess.STDOUT).returncode


def stamp(t0: float) -> str:
    return time.strftime("%H:%M:%S") + f" (+{(time.time() - t0) / 60:.0f} min)"


def main():
    refresh = "--refresh" in sys.argv[1:]
    t0 = time.time()
    results = {}
    if "--parallel" not in sys.argv[1:]:
        for name in ORDER:
            print(f"== {name}", flush=True)
            results[name] = run(name, refresh)
    else:
        logs = ready(LOG_DIR)

        def lane(item):
            lname, pulls = item
            for name in pulls:
                print(f"{stamp(t0)}  [{lname}] start {name}", flush=True)
                results[name] = rc = run(name, refresh, logs / f"{name}.log")
                print(f"{stamp(t0)}  [{lname}] {'done' if rc == 0 else f'FAILED (exit {rc})'} {name}", flush=True)

        print(f"logs in {logs}", flush=True)
        with ThreadPoolExecutor(len(LANES)) as ex:
            list(ex.map(lane, LANES.items()))
    failed = [n for n, rc in results.items() if rc != 0]
    print(f"finished in {(time.time() - t0) / 60:.0f} min; " + (f"FAILED: {', '.join(failed)}" if failed else "all pulls succeeded"))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
