# tariff_chain: data pulls

These Python programs download every source used by the tariff_chain project (the state × industry tariff chain
and its reduced form). They also convert each source into the flat CSV files that the Stata do-files read. The
Stata code is in `code/stata` (00a-00b build the data, 01-10 estimate the chain; `run_one.do <stage>` runs one
stage with a log). Paths are set by hand: `ROOT` in `_common.do` and the `cd` line at the top of `01_theta.do`.
`docs/theta_guide.tex` walks through rebuilding theta step by step, with check values.

A pull skips any download that is already on disk, so an interrupted run can simply be restarted.

## Setup

1. Install the requirements (Python 3.9+):
   ```
   cd tariff_chain_pull
   python -m pip install -r requirements.txt
   ```
2. **Set the directories.** Open `code/pull/common.py` and fill in the block at the top. Every directory is set
   by hand and used as a global by the pulls; nothing is derived from where the code sits.

   | Global | Stata expects it at | Holds |
   |---|---|---|
   | `ENV_FILE` | — | the `.env` file with the keys (a file, not a directory; may be empty if the keys are environment variables) |
   | `BEA_GDP_DIR` | `data/raw/bea_gdp` | BEA GDP by industry |
   | `BEA_IO_DIR` | `data/raw/bea_io` | BEA input–output tables and concordance |
   | `QCEW_DIR` | `data/raw/qcew` | BLS QCEW state area files |
   | `BLS_PRICES_DIR` | `data/raw/bls_prices` | BLS import and producer price indexes |
   | `CENSUS_REFERENCE_DIR` | `data/raw/census_reference` | concordances, HS10 weights, country codes |
   | `CENSUS_IMPORTS_DIR` | `data/raw/census_imports` | state imports, converted CSVs |
   | `CENSUS_IMPORTS_JSON_DIR` | `data/raw/census_imports/json` | state imports, raw API responses |
   | `CENSUS_EXPORTS_DIR` | `data/raw/census_exports` | state exports, converted CSVs |
   | `CENSUS_EXPORTS_JSON_DIR` | `data/raw/census_exports/json` | state exports, raw API responses |
   | `CENSUS_SHAPES_DIR` | `data/raw/census_shapes` | state boundary shapefile |
   | `RETALIATION_DIR` | `data/raw/retaliation` | the bundled decrees (see below); outputs are written here too |
   | `USITC_DIR` | `data/raw/usitc` | USITC DataWeb tariffs, converted files |
   | `USITC_RESPONSES_DIR` | `data/raw/usitc/responses` | USITC DataWeb raw responses |
   | `LOG_DIR` | — | one log per pull, for `run_pulls.py --parallel` |
   | `TARIFF_STATES_DIR` | — | `seed_from_cache.py` only; leave empty on a new machine |

   - Give full paths. Missing directories are created.
   - A pull stops with an error that lists the unset directories if one it needs is empty.
   - The middle column is the layout the Stata code reads (`$ROOT/data/raw/...`). Keeping it means the files can
     be copied back unchanged.
3. **Set the keys.** Copy `.env.example` to the file named in `ENV_FILE` and fill it in. Values are read from the
   environment or that file and are never printed.

   | Variable | Used by | Where to get it |
   |---|---|---|
   | `BEA_API_KEY` | `pull_bea_gdp` | https://apps.bea.gov/API/signup/ |
   | `BLS_API_KEY` | `pull_bls_prices` | https://data.bls.gov/registrationEngine/ |
   | `CENSUS_API_KEY` | `pull_census_imports`, `_exports`, `_reference` | https://api.census.gov/data/key_signup.html |
   | `DATAWEB_API_KEY` | `pull_usitc` | https://dataweb.usitc.gov (account → API token) |
   | `CONTACT_EMAIL` | BLS and Census file servers (User-Agent) | your email |

## Run

```
python code/pull/run_pulls.py                     # one pull after another, output on the console
python code/pull/run_pulls.py --parallel          # one lane per provider, lanes at the same time
python code/pull/pull_qcew.py [--refresh]         # a single source
```

Add `--refresh` to any of these to re-download everything.

How `--parallel` works:
- The pulls do not depend on each other, so running them in parallel does not change the result.
- The lanes are Census (reference → imports → exports → shapes), BLS (QCEW → prices), BEA, USITC and retaliation.
  The lanes run at the same time; within a lane the pulls run in turn.
- The lanes are split by provider because the pulls in a lane share a server and an API key, and Census imports
  and exports already make 6 requests at a time. Running every pull against one server at once would invite
  throttling.
- Total time is set by the slowest lane, usually Census exports or USITC.
- The console shows each pull's start and end. Full output goes to `LOG_DIR/<pull>.log`.
- A failed pull does not stop the others. The run ends with a list of failures and exit code 1.

| Program | Source | Approx. size on disk |
|---|---|---|
| `pull_bea_gdp` | BEA GDP by industry, quarterly value added (nominal and real) | 2 MB |
| `pull_bea_io` | BEA 2017 detailed Use table and the industry–NAICS concordance | 16 MB |
| `pull_qcew` | BLS QCEW state area files, 2014–2026Q2 | 1.4 GB |
| `pull_bls_prices` | BLS import price (MXP) and producer price (PPI) indexes | 1 MB |
| `pull_census_reference` | HS10 → NAICS concordances, 2024 HS10 trade weights, country codes | 4 MB |
| `pull_census_imports` | State imports by HS6 × country × month, for 2017 and 2024 | 750 MB |
| `pull_census_exports` | State exports by HS6 × country × month, 2015–2026 | 8.6 GB |
| `pull_census_shapes` | Census state boundary file (for the maps) | 0.4 MB |
| `pull_retaliation` | Retaliatory tariff lines, extracted from the decrees (see below) | 24 MB |
| `pull_usitc` | USITC DataWeb imports and calculated duties by HS6 × partner × month | 600 MB |

Notes on run time:
- Census exports and USITC are by far the slowest pulls; expect hours.
- USITC splits any request that DataWeb declines as too large, and saves each response as it arrives, so it can
  be restarted.

Each program's docstring lists its raw files and its outputs.

## Retaliation decrees (bundled)

This package's `data/raw/retaliation/` holds the decree documents; point `RETALIATION_DIR` at it, or at a copy.
They were saved by hand because the issuing sites do not serve automated requests reliably:
- China's State Council Tariff Commission annexes, with their `pdftotext` output;
- the Canada Gazette and Department of Finance lists;
- EU Implementing Regulation 2018/886;
- the ITA Foreign Retaliation Product Matrix (2022).

`pull_retaliation.py` extracts the line-level measures from these documents into `retaliation_lines.csv` and
`ita_matrix_lines.csv`. The text extractions are bundled too, so `pdftotext` is not needed. Run from these files,
the program reproduces the original output exactly.

## Moving the data back

The Stata code reads `$ROOT/data/raw/<name>/`. Copy each directory into the tariff_chain project's `data/raw/`
under the name in the table above.

`seed_from_cache.py` is only for the original machine. It copies files already downloaded by the earlier
tariff_states project (`TARIFF_STATES_DIR`) into the pull directories, so the pulls do not fetch them again. It is
not needed on a fresh machine.
