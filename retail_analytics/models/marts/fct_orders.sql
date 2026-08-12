-- Primary Fact table for overall retail sales analytics
{{ config(materialized='table') }}

WITH orders AS (
    SELECT * FROM {{ ref('stg_orders') }}
),

customers AS (
    SELECT * FROM {{ ref('stg_customers') }}
),

stores AS (
    SELECT * FROM {{ ref('stg_stores') }}
),

order_summaries AS (
    SELECT * FROM {{ ref('int_order_items_summarized') }}
),

final AS (
    SELECT
        -- Grain: 1 row per order
        o.order_id,
        o.order_placed_at,
        CAST(o.order_placed_at AS DATE) AS order_date_key,
        o.order_status,
        
        -- Foreign Key Dimensions
        c.customer_id,
        c.customer_full_name,
        s.store_id,
        s.store_name,
        s.store_country,
        
        -- Financial Metrics joined from intermediate line-item summary
        COALESCE(os.total_items_count, 0) AS total_items_count,
        COALESCE(os.total_quantity_ordered, 0) AS total_quantity_ordered,
        COALESCE(os.gross_order_amount_usd, 0.00) AS gross_order_amount_usd,
        COALESCE(os.total_order_discount_usd, 0.00) AS total_order_discount_usd,
        COALESCE(os.net_order_amount_usd, 0.00) AS net_order_amount_usd
    FROM orders o
    LEFT JOIN customers c ON o.customer_id = c.customer_id
    LEFT JOIN stores s ON o.store_id = s.store_id
    LEFT JOIN order_summaries os ON o.order_id = os.order_id
)

SELECT * FROM final