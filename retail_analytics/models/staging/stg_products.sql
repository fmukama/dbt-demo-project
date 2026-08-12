-- Extract raw product catalog records
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'products') }}
),

renamed AS (
    SELECT
        -- Primary key identifier for products
        product_id AS product_id,
        
        -- Foreign key to supplier
        supplier_id AS supplier_id,
        
        -- Clean product attributes
        TRIM(product_name) AS product_name,
        TRIM(category) AS product_category,
        
        -- Cast monetary price to standard numeric format
        CAST(unit_price AS NUMBER(10,2)) AS default_unit_price_usd,
        
        -- Standardize creation timestamp
        CAST(created_at AS TIMESTAMP_NTZ) AS product_created_at
    FROM source
)

SELECT * FROM renamed