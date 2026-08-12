# Project Writeup: E-Commerce Retail Analytics Engine

## 1. Executive Problem Statement

_Global Retail Corp_ operates a multi-store e-commerce platform processing thousands of customer transactions daily across multiple product categories and suppliers. Currently, raw operational data is dumped directly into Snowflake across seven isolated relational tables (`orders`, `customers`, `dates`, `orderitems`, `products`, `stores`, `suppliers`).

The business analytics team faces critical bottlenecks:

1. **Performance & Redundancy:** Querying raw operational tables directly causes heavy compute costs and slow BI dashboard loads.
2. **Lack of Business Standards:** Revenue calculations, order statuses, and customer metrics are computed inconsistently across different teams.
3. **Data Quality Issues:** Null values, orphaned order items, and unvalidated product prices undermine executive trust in operational reports.

## 2. Business Objectives

Build an enterprise-grade dbt transformation engine in Snowflake to transform raw staging tables into clean, denormalized, BI-ready Dimensional and Fact tables (Kimball Methodology).

## 3. Project Deliverables

- **Staging Layer (`models/staging/`):** 7 atomic staging views providing 1:1 cleaned, standardized interfaces over raw Snowflake sources.
- **Intermediate Layer (`models/intermediate/`):** Ephemeral / View models handling complex joins, price calculations, and line-item aggregations.
- **Marts Layer (`models/marts/`):**
  - `fct_orders`: Grain of 1 row per order with aggregated financial metrics (gross revenue, discounts, net revenue, item count).
  - `dim_customers`: Grain of 1 row per customer with lifetime metrics (total spend, order count, first/last order date).
  - `dim_products`: Grain of 1 row per product enriched with supplier and category details.
- **Data Quality Suite:** Automated dbt schema tests enforcing `unique`, `not_null`, and `relationships` (foreign key constraints) on all primary and surrogate keys.
- **Documentation & Lineage:** Generated DAG lineage graph visible inside VS Code and documented model schemas in YAML.
