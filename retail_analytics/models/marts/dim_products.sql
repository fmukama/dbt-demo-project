-- Materialize product dimension as a physical table for fast BI joins
{{ config(materialized='table') }}

WITH products AS (
    SELECT * FROM {{ ref('stg_products') }}
),

suppliers AS (
    SELECT * FROM {{ ref('stg_suppliers') }}
),

joined AS (
    SELECT
        p.product_id,
        p.product_name,
        p.product_category,
        p.default_unit_price_usd,
        
        -- Enriched supplier attributes
        s.supplier_id,
        s.supplier_name,
        s.supplier_country,
        
        p.product_created_at
    FROM products p
    LEFT JOIN suppliers s ON p.supplier_id = s.supplier_id
)

SELECT * FROM joined