# tariff_chain: data pulls

These Python programs download every source used by the tariff_chain project (the state × industry tariff chain
and its reduced form). They also convert each source into the flat CSV files that the Stata do-files read. The
Stata code is not included here.

Every pull writes to `data/raw/<source>/`, relative to this folder. A pull skips any download that is already on
disk, so an interrupted run can simply be restarted.

## Setup

```
cd tariff_chain_pull
python -m pip install -r requirements.txt      # Python 3.9+
cp .env.example .env                           # then fill in the keys
```

`.env` needs the following. Values are read from the environment or `.env` and are never printed.

| Variable | Used by | Where to get it |
|---|---|---|
| `BEA_API_KEY` | `pull_bea_gdp` | https://apps.bea.gov/API/signup/ |
| `BLS_API_KEY` | `pull_bls_prices` | https://data.bls.gov/registrationEngine/ |
| `CENSUS_API_KEY` | `pull_census_imports`, `_exports`, `_reference` | https://api.census.gov/data/key_signup.html |
| `DATAWEB_API_KEY` | `pull_usitc` | https://dataweb.usitc.gov (account → API token) |
| `CONTACT_EMAIL` | BLS and Census file servers (User-Agent) | your email |

## Run

Run all pulls:

```
python code/pull/run_pulls.py              # add --refresh to re-download everything
```

Or run one source at a time:

```
python code/pull/pull_qcew.py [--refresh]
```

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

`data/raw/retaliation/` holds the decree documents. They were saved by hand because the issuing sites do not serve
automated requests reliably:
- China's State Council Tariff Commission annexes, with their `pdftotext` output;
- the Canada Gazette and Department of Finance lists;
- EU Implementing Regulation 2018/886;
- the ITA Foreign Retaliation Product Matrix (2022).

`pull_retaliation.py` extracts the line-level measures from these documents into `retaliation_lines.csv` and
`ita_matrix_lines.csv`. The text extractions are bundled too, so `pdftotext` is not needed. Run from these files,
the program reproduces the original output exactly.

## Moving the data back

The Stata code reads `$ROOT/data/raw/`. To use the result, copy this folder's `data/raw/` into the tariff_chain
project's `data/raw/`; the folder layout is the same.

`seed_from_cache.py` is only for the original machine. It copies files already downloaded by the earlier
tariff_states project, so the pulls do not fetch them again. It is not needed on a fresh machine.
