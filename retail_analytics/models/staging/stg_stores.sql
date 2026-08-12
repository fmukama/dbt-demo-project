-- Extract raw store location records
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'stores') }}
),

renamed AS (
    SELECT
        -- Primary key identifier for retail stores
        store_id AS store_id,
        
        -- Clean store location attributes
        TRIM(store_name) AS store_name,
        TRIM(city) AS store_city,
        TRIM(country) AS store_country,
        
        -- Standardize timestamp
        CAST(created_at AS TIMESTAMP_NTZ) AS store_opened_at
    FROM source
)

SELECT * FROM renamed