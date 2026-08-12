-- Extract raw order line items from the source database
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'orderitems') }}
),

renamed AS (
    SELECT
        -- Surrogate primary key for individual order line items
        item_id AS order_item_id,
        
        -- Foreign keys connecting line items to orders and products
        order_id AS order_id,
        product_id AS product_id,
        
        -- Cast numeric quantities and unit prices
        CAST(quantity AS INT) AS item_quantity,
        CAST(unit_price AS NUMBER(10,2)) AS unit_price_usd,
        CAST(discount AS NUMBER(10,2)) AS unit_discount_usd,
        
        -- Derived metric: calculate total gross price per line item BEFORE discount
        CAST(quantity * unit_price AS NUMBER(10,2)) AS gross_item_total_usd,
        
        -- Derived metric: calculate total net price AFTER applying line item discount
        CAST((quantity * unit_price) - (quantity * discount) AS NUMBER(10,2)) AS net_item_total_usd
    FROM source
)

SELECT * FROM renamed