-- Use CTEs (Common Table Expressions) to keep the transformation structure clean and modular
WITH source AS (
    -- {{ source('retail_raw', 'orders') }} references the raw source table defined in _staging__sources.yml
    SELECT * FROM {{ source('retail_raw', 'orders') }}
),

renamed AS (
    SELECT
        -- Standardize column names to match common entity conventions (snake_case)
        order_id AS order_id,
        customer_id AS customer_id,
        store_id AS store_id,
        
        -- Explicitly cast timestamps to standard TIMESTAMP_NTZ (No Time Zone) for consistent timezone handling
        CAST(order_date AS TIMESTAMP_NTZ) AS order_placed_at,
        
        -- Clean string fields: trim whitespace and standardize casing to lower
        LOWER(TRIM(status)) AS order_status
    FROM source
)

-- Output the clean, standardized staging dataset
SELECT * FROM renamed