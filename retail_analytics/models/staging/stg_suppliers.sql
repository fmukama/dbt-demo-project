-- Extract raw supplier records
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'suppliers') }}
),

renamed AS (
    SELECT
        -- Primary key identifier for vendors/suppliers
        supplier_id AS supplier_id,
        
        -- Clean supplier attributes
        TRIM(supplier_name) AS supplier_name,
        LOWER(TRIM(contact_email)) AS supplier_email,
        TRIM(country) AS supplier_country
    FROM source
)

SELECT * FROM renamed