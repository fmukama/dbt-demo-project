# retail_analytics — dbt project

This is the dbt project itself. Setup instructions, credential handling, and the
full command reference live in the [repository README](../README.md).

Before running anything, load credentials from the repo root:

```bash
cd ..
. ./load-env.sh          # Windows PowerShell: . .\load-env.ps1
cd retail_analytics
```

Then:

```bash
dbt debug     # verify the connection
dbt build     # run + test in dependency order
```

To skip the loader, `dotenv -f ../.env run -- dbt build` works the same way on
every platform.

## Layout

```
models/
├── staging/       # 1:1 cleaned views over RAW sources
├── intermediate/  # joins, price calculations, line-item aggregation
└── marts/         # fct_orders, dim_customers, dim_products
```

Raw source tables are created and seeded by
[setup_snowflake_raw_data.sql](../setup_snowflake_raw_data.sql) in the repo root.

## Resources

- [dbt documentation](https://docs.getdbt.com/docs/introduction)
- [Discourse](https://discourse.getdbt.com/) for common questions
- [Community Slack](https://community.getdbt.com/) for live discussion
