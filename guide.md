# Execution Guide: Setting Up dbt with Snowflake & VS Code

This guide provides the exact setup workflow to execute the E-Commerce Analytics dbt project using Snowflake and VS Code.

---

## Phase 1: Environment & VS Code Preparation

### 1. Install Required VS Code Extensions
Open VS Code (`Ctrl+Shift+X` or `Cmd+Shift+X`) and install:
* **dbt Power User** (`innoverio.vscode-dbt-power-user`)
* **Jinja** (`samuelcolvin.jinjahtml`)
* **Snowflake** (`snowflake.snowflake-vsc`)

### 2. Configure Python Environment
Open your VS Code integrated terminal (`` Ctrl+` ``) and set up dbt with the Snowflake adapter:

```powershell
# Create and activate a virtual environment
python -m venv .venv
.\.venv\Scripts\activate        # macOS/Linux: source .venv/bin/activate

# Install dbt for Snowflake
pip install dbt-snowflake

# Confirm the adapter registered
dbt --version
```

Expected output — Core and the Snowflake plugin both listed:

```
Core:
  - installed: 1.12.1
Plugins:
  - snowflake: 1.12.0
```

> **Note on dbt Fusion.** The dbt Power User extension may install its own `dbt-fusion 2.0-preview` engine alongside dbt Core. They read the same `profiles.yml` but report errors differently — Fusion labels connection problems as `AuthenticationFailed (dbt1011)` even when credentials are fine. When troubleshooting, trust the dbt Core CLI from your venv.

---

## Phase 2: Scaffold the Project

```powershell
dbt init retail_analytics
```

The interactive prompts, in order:

| Prompt | Answer |
| --- | --- |
| Which database would you like to use? | `snowflake` |
| account (https://<this_value>.snowflakecomputing.com) | Your account identifier, e.g. `RCFIMXB-BC31059` |
| user | Your Snowflake username |
| desired authentication type | `password` (or `keypair`) |
| password | Your password (input is hidden) |
| role | `DBT_ROLE` |
| warehouse | `DBT_WH` |
| database | `RETAIL_DB` |
| schema | `DEV` |
| threads | `4` |

### ⚠️ The account identifier — the #1 setup failure

Enter the identifier **only**. Do **not** append `.snowflakecomputing.com`.

```
✅ RCFIMXB-BC31059
❌ RCFIMXB-BC31059.snowflakecomputing.com
```

dbt appends the domain itself. Including it produces the doubled host
`RCFIMXB-BC31059.snowflakecomputing.com.snowflakecomputing.com`, which fails TLS
certificate validation and surfaces as a misleading *authentication* error.

Find yours in Snowsight: **bottom-left account menu → hover your account → Copy account identifier**. It arrives as `ORGNAME.ACCOUNTNAME` — swap the dot for a hyphen: `ORGNAME-ACCOUNTNAME`.

`dbt init` writes the profile to `C:\Users\<you>\.dbt\profiles.yml` (macOS/Linux: `~/.dbt/profiles.yml`).

---

## Phase 3: Move Credentials Into `.env`

`dbt init` writes your password in plaintext. Replace it with environment variables so no secret sits in a config file.

### 1. Create `.env` in the repo root

```ini
SNOWFLAKE_ACCOUNT=RCFIMXB-BC31059
SNOWFLAKE_USER=dataSnow
SNOWFLAKE_PASSWORD=your_password_here
SNOWFLAKE_ROLE=ACCOUNTADMIN
SNOWFLAKE_DATABASE=Retail_DB
SNOWFLAKE_WAREHOUSE=DBT_WH
SNOWFLAKE_SCHEMA=DEV
```

Confirm `.env` is gitignored before committing anything:

```powershell
git check-ignore -v .env      # should print the matching .gitignore rule
```

### 2. Point `profiles.yml` at those variables

Edit `~/.dbt/profiles.yml`:

```yaml
retail_analytics:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: "{{ env_var('SNOWFLAKE_ACCOUNT') }}"
      user: "{{ env_var('SNOWFLAKE_USER') }}"
      password: "{{ env_var('SNOWFLAKE_PASSWORD') }}"
      role: "{{ env_var('SNOWFLAKE_ROLE') }}"
      database: "{{ env_var('SNOWFLAKE_DATABASE') }}"
      warehouse: "{{ env_var('SNOWFLAKE_WAREHOUSE') }}"
      schema: "{{ env_var('SNOWFLAKE_SCHEMA') }}"
      threads: 4
      client_session_keep_alive: false
```

The `profile:` key in `dbt_project.yml` must match the top-level key here (`retail_analytics`).

### 3. Load `.env` into the shell

**dbt does not read `.env` automatically.** `env_var()` only reads variables already present in the environment, so the file needs loading first. The repo root has a loader for each platform:

```bash
. ./load-env.sh         # macOS / Linux / Git Bash
```
```powershell
. .\load-env.ps1        # Windows PowerShell
```

The leading dot matters. It *sources* the script into your current shell; without it the script runs in a child process, sets the variables there, and exits — your shell is unchanged and dbt sees nothing.

**Portable alternative.** `python-dotenv` (in `requirements.txt`) scopes the variables to one command with identical syntax on every OS, so nothing needs sourcing:

```bash
dotenv -f ../.env run -- dbt debug
```

Use this if you would rather not maintain shell scripts, or in CI where sourcing is awkward. The tradeoff is the prefix on every command.

---

## Phase 4: Verify the Connection

```powershell
cd retail_analytics
dbt debug
```

Read the `Connection:` block it echoes — `account` should have **no** domain suffix. Success ends with:

```
Connection test: [OK connection ok]
All checks passed!
```

Then confirm the project builds end to end:

```powershell
dbt run
dbt test
```

---

## Phase 5: Daily Workflow

Once per terminal session:

```bash
source .venv/bin/activate       # Windows PowerShell: .\.venv\Scripts\activate
. ./load-env.sh                 # Windows PowerShell: . .\load-env.ps1
cd retail_analytics
```

Then:

| Command | Purpose |
| --- | --- |
| `dbt debug` | Verify connection and config |
| `dbt run` | Build all models |
| `dbt run --select stg_orders+` | Build one model and everything downstream |
| `dbt run --full-refresh` | Rebuild incremental models from scratch |
| `dbt test` | Run all schema and data tests |
| `dbt build` | `run` + `test` in dependency order |
| `dbt compile` | Render Jinja to SQL without executing |
| `dbt docs generate && dbt docs serve` | Build and open the lineage DAG |
| `dbt clean` | Delete `target/` and `dbt_packages/` |

---

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `250001: Could not connect to Snowflake backend` / `x509: certificate is valid for *.snowflakecomputing.com, not <acct>.snowflakecomputing.com.snowflakecomputing.com` | `.snowflakecomputing.com` appended to `account` | Strip the suffix — identifier only |
| `AuthenticationFailed (dbt1011)` | Usually the same account-suffix bug, mislabeled by dbt Fusion | Check the `account` value before suspecting the password |
| `Env var required but not provided: 'SNOWFLAKE_ACCOUNT'` | `.env` not loaded into this shell | `. ./load-env.sh` (or `. .\load-env.ps1`) — leading dot included |
| `The profile 'retail_analytics' does not have a target named 'prod'` | `--target prod` passed, but only `dev` is defined | Drop the flag, or add a `prod:` block under `outputs:` |
| `Runtime Error: Could not find profile named 'retail_analytics'` | `profile:` in `dbt_project.yml` ≠ top-level key in `profiles.yml` | Make the two strings identical |
| `Database Error: Object does not exist, or operation cannot be performed` | Role lacks grants, or database/schema not yet created | Verify grants in Snowsight; `CREATE SCHEMA IF NOT EXISTS RETAIL_DB.DEV` |
| Extension shows stale credentials after a `profiles.yml` edit | dbt Power User caches the parsed profile | `Ctrl+Shift+P` → **Developer: Reload Window** |

### Reading the real error

`dbt debug` prints a summary; the full stack trace lands in `retail_analytics/logs/dbt.log`.

```bash
tail -n 50 retail_analytics/logs/dbt.log
# Windows PowerShell: Get-Content retail_analytics\logs\dbt.log -Tail 50
```

Add `--debug` for verbose console output: `dbt --debug debug`.

---

## Files to Keep (and Not Commit)

| Path | Committed? | Notes |
| --- | --- | --- |
| `.env` | ❌ No | Real secrets. Gitignored. |
| `.env.example` | ✅ Yes | Same keys, blank values — tells the next person what to set |
| `load-env.sh` / `load-env.ps1` | ✅ Yes | No secrets in them, just the loaders |
| `~/.dbt/profiles.yml` | ❌ No | Lives outside the repo by design |
| `retail_analytics/target/` | ❌ No | Build artifacts, regenerated every run |
| `retail_analytics/logs/` | ❌ No | Can contain query text |
| `dbt_packages/` | ❌ No | Restored by `dbt deps` |

## Onboarding a New Machine

**macOS / Linux**

```bash
git clone <repo-url>
cd dbt
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env            # then fill in the real values
. ./load-env.sh

cd retail_analytics
dbt deps
dbt debug
```

**Windows PowerShell**

```powershell
git clone <repo-url>
cd dbt
python -m venv .venv
.\.venv\Scripts\activate
pip install -r requirements.txt

Copy-Item .env.example .env     # then fill in the real values
. .\load-env.ps1

cd retail_analytics
dbt deps
dbt debug
```
