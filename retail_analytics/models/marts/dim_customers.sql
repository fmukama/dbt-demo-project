-- Materialize customer dimension with customer lifetime value (LTV) metrics
{{ config(materialized='table') }}

WITH customers AS (
    SELECT * FROM {{ ref('stg_customers') }}
),

orders AS (
    SELECT * FROM {{ ref('stg_orders') }}
),

order_items AS (
    SELECT * FROM {{ ref('int_order_items_summarized') }}
),

-- Aggregate customer purchasing history
customer_orders AS (
    SELECT
        o.customer_id,
        COUNT(o.order_id) AS total_orders_placed,
        MIN(o.order_placed_at) AS first_order_date,
        MAX(o.order_placed_at) AS most_recent_order_date,
        SUM(i.net_order_amount_usd) AS lifetime_spend_usd
    FROM orders o
    LEFT JOIN order_items i ON o.order_id = i.order_id
    WHERE o.order_status != 'cancelled'
    GROUP BY o.customer_id
),

final AS (
    SELECT
        c.customer_id,
        c.customer_full_name,
        c.email_address,
        c.phone_number,
        c.customer_signed_up_at,
        
        -- COALESCE handles new customers with zero orders
        COALESCE(co.total_orders_placed, 0) AS total_orders_placed,
        co.first_order_date,
        co.most_recent_order_date,
        COALESCE(co.lifetime_spend_usd, 0.00) AS lifetime_spend_usd,
        
        -- Customer status categorization
        CASE 
            WHEN co.total_orders_placed IS NULL THEN 'New / No Purchases'
            WHEN co.total_orders_placed >= 2 THEN 'Repeat Customer'
            ELSE 'One-Time Customer'
        END AS customer_segment
    FROM customers c
    LEFT JOIN customer_orders co ON c.customer_id = co.customer_id
)

SELECT * FROM final