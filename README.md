# E-Commerce Retail Analytics — dbt + Snowflake

A dbt transformation engine that turns seven raw operational tables into
BI-ready dimensional and fact models in Snowflake (Kimball methodology).

| Document | Purpose |
| --- | --- |
| [writeup.md](writeup.md) | Business problem, objectives, and deliverables |
| [guide.md](guide.md) | Full setup walkthrough — `dbt init`, profiles, troubleshooting |
| **README.md** (this file) | How to run everything, day to day |

---

## Repository Layout

```
dbt/
├── .env                          # real credentials — gitignored, never commit
├── .env.example                  # template: copy to .env and fill in
├── load-env.sh                   # loads .env into the shell (macOS/Linux/Git Bash)
├── load-env.ps1                  # same, for Windows PowerShell
├── requirements.txt              # Python dependencies
├── setup_snowflake_raw_data.sql  # builds + seeds the RAW layer (mimics Airbyte)
├── guide.md / writeup.md         # setup guide / project brief
└── retail_analytics/             # the dbt project itself
    ├── dbt_project.yml
    ├── models/                   # staging → intermediate → marts
    ├── tests/  macros/  seeds/  snapshots/
    └── logs/                     # dbt.log — the real error detail lives here
```

Credentials live in `.env`; `~/.dbt/profiles.yml` only references them via
`env_var()`, so no secret is stored in a config file.

---

## First-Time Setup

```bash
# 1. Clone and enter the repo
git clone <repo-url>
cd dbt

# 2. Create the virtual environment and install dependencies
python -m venv .venv
source .venv/bin/activate             # Windows PowerShell: .\.venv\Scripts\activate
pip install -r requirements.txt

# 3. Supply your Snowflake credentials
cp .env.example .env                  # Windows: Copy-Item .env.example .env
```

Then edit `.env` with your real values.

> **The one setting that trips everyone up:** `SNOWFLAKE_ACCOUNT` takes the
> identifier **only** — `RCFIMXB-BC31059`, *not*
> `RCFIMXB-BC31059.snowflakecomputing.com`. dbt appends the domain itself, and
> including it produces a doubled hostname that fails TLS verification and
> reports as an *authentication* error. See [guide.md](guide.md) for details.

```bash
# 4. Load credentials into the shell
. ./load-env.sh                       # Windows PowerShell: . .\load-env.ps1
```

Then build the RAW layer by running `setup_snowflake_raw_data.sql` — open it in
VS Code and execute it with the Snowflake extension, or paste it into a Snowsight
worksheet (see [below](#running-sql-files)). Finally:

```bash
cd retail_analytics
dbt debug                             # expect: All checks passed!
dbt build
```

---

## Every Session

Environment variables do not survive between terminals, so once per new shell:

**macOS / Linux / Git Bash**

```bash
source .venv/bin/activate
. ./load-env.sh
cd retail_analytics
```

**Windows PowerShell**

```powershell
.\.venv\Scripts\activate
. .\load-env.ps1
cd retail_analytics
```

The leading dot is not decoration — it *sources* the script into your current
shell. Running `./load-env.sh` or `.\load-env.ps1` without it spawns a child
process, sets the variables there, and exits; your shell is left unchanged and
dbt fails with `Env var required but not provided`.

### Skipping the loader entirely

If you would rather not source anything, `python-dotenv` (already in
`requirements.txt`) scopes the variables to a single command, on every platform:

```bash
cd retail_analytics
dotenv -f ../.env run -- dbt build
```

This is the most portable option — no shell script, no sourcing, identical
syntax on Windows, macOS, and Linux. The tradeoff is the prefix on every
command, which gets tedious in a tight edit-run loop.

---

## Running SQL Files

Raw-layer SQL is run interactively as you edit it, not through a build step.

**In VS Code (recommended)** — the **Snowflake** extension
(`snowflake.snowflake-vsc`) is listed in [guide.md](guide.md). Open the `.sql`
file, pick your connection in the Snowflake panel, then use the **Run** action
the extension places above each statement to execute a single statement, or
select a block and run just the selection. That is the fastest loop while
iterating on a query: edit, run, read the grid, repeat.

**In Snowsight** — open a worksheet, paste the file, and use **Run All**, or
place the cursor in one statement and use **Run** to execute only that one.

**From the CLI** — if you have `snowsql` installed:

```bash
. ./load-env.sh
snowsql -a "$SNOWFLAKE_ACCOUNT" -u "$SNOWFLAKE_USER" -f setup_snowflake_raw_data.sql
```

On PowerShell the variables are spelled `$env:SNOWFLAKE_ACCOUNT` and
`$env:SNOWFLAKE_USER`.

### `setup_snowflake_raw_data.sql`

Creates the warehouse, database, `RAW` and `DEV` schemas, seven raw tables,
~2,000 generated orders, and a set of deliberate data-quality defects. It uses
`CREATE OR REPLACE`, so it is **idempotent** — re-running rebuilds an identical
warehouse rather than duplicating rows, which means you can safely re-run it
after every edit.

The file is organised in numbered sections, so you can run just the part you are
working on rather than the whole script:

| Section | Line | Contents |
| --- | --- | --- |
| 1 | 30 | Environment & infrastructure — warehouse, database, `RAW`/`DEV` schemas |
| 2 | 55 | Raw table DDL |
| 3 | 150 | Dimension seed data — stores, suppliers, products, customers, calendar |
| 4 | 300 | Fact fixtures — hand-written orders with known, checkable totals |
| 5 | 338 | Bulk fact volume — ~2,000 generated orders and their line items |
| 6 | 424 | Deliberate data-quality defects |
| 7 | 495 | Verification queries |

Section 7 returns row counts, referential-integrity checks, a defect catalogue,
and revenue by status. In every case `found` should equal `planted`; a **higher**
number means the generated data has a genuine problem worth investigating.

---

## dbt Commands

Run these from inside `retail_analytics/`.

| Command | Purpose |
| --- | --- |
| `dbt debug` | Verify connection, profile, and config |
| `dbt build` | `run` + `test` in dependency order — the usual command |
| `dbt run` | Build all models, no tests |
| `dbt test` | Run all tests |
| `dbt run --select stg_orders` | Build one model |
| `dbt run --select stg_orders+` | That model and everything downstream |
| `dbt run --select +fct_orders` | That model and everything upstream |
| `dbt test --select source:*` | Test the RAW sources only |
| `dbt run --full-refresh` | Rebuild incremental models from scratch |
| `dbt compile` | Render Jinja to SQL without executing |
| `dbt docs generate` then `dbt docs serve` | Build and open the lineage DAG |
| `dbt clean` | Delete `target/` and `dbt_packages/` |
| `dbt deps` | Install packages from `packages.yml` |

---

## The Deliberate Defects

Section 6 of the setup script plants ~30 broken rows — duplicate primary keys,
null required fields, orphaned foreign keys, invalid prices and quantities,
inconsistent status casing, unnormalised emails. They exist so the test suite
has real problems to catch; a suite that only ever runs green against clean data
proves nothing.

They occupy reserved ID ranges (`orders`/`orderitems` 90001+, `customers` 9001+,
`products` 901+) so they are easy to find, count, or delete. Comment out
section 6 and re-run for a clean warehouse.

**Test severity split.** Source tests on `RAW` should be `severity: warn` — the
raw layer is *expected* to be dirty, and erroring there leaves a permanently red
suite you learn to ignore. Model tests on staging should be `severity: error`;
they pass only once staging actually repairs each defect, which is what proves
the cleaning logic works. Section 7d of the SQL file lists every planted defect
next to the dbt test that should flag it — use it as the spec for the suite.

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `Env var required but not provided: 'SNOWFLAKE_ACCOUNT'` | Source the loader — `. ./load-env.sh` or `. .\load-env.ps1`, leading dot included |
| `250001: Could not connect` / `x509: certificate is valid for ...` | Remove `.snowflakecomputing.com` from `SNOWFLAKE_ACCOUNT` |
| `AuthenticationFailed (dbt1011)` | Usually the same account-suffix bug, mislabeled — check the account before the password |
| `does not have a target named 'prod'` | Only `dev` is defined; drop `--target prod` |
| `Could not find profile named 'retail_analytics'` | `profile:` in `dbt_project.yml` must match the top-level key in `profiles.yml` |
| Stale credentials in VS Code | `Ctrl+Shift+P` → **Developer: Reload Window** |

Full error detail is in `retail_analytics/logs/dbt.log`:

```bash
tail -n 50 retail_analytics/logs/dbt.log
# Windows PowerShell: Get-Content retail_analytics\logs\dbt.log -Tail 50
```

[guide.md](guide.md) has the extended troubleshooting table.
