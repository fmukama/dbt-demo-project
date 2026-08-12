-- Ephemeral model: pre-aggregates order items by order_id to make fct_orders a clean 1:1 join
{{ config(materialized='ephemeral') }}

WITH line_items AS (
    SELECT * FROM {{ ref('stg_orderitems') }}
),

aggregated AS (
    SELECT
        order_id,
        
        -- Quantity & item counts
        COUNT(order_item_id) AS total_items_count,
        SUM(item_quantity) AS total_quantity_ordered,
        
        -- Financial aggregations per order
        SUM(gross_item_total_usd) AS gross_order_amount_usd,
        SUM(item_quantity * unit_discount_usd) AS total_order_discount_usd,
        SUM(net_item_total_usd) AS net_order_amount_usd
    FROM line_items
    GROUP BY order_id
)

SELECT * FROM aggregated