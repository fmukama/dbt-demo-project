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
Open your VS Code integrated terminal (`Ctrl+\``) and set up dbt with the Snowflake adapter:
```bash
# Create and activate a virtual environment
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dbt for Snowflake
pip install dbt-snowflake