-- Extract raw customer records from the raw schema
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'customers') }}
),

renamed AS (
    SELECT
        -- Primary key identifier for customers
        customer_id AS customer_id,
        
        -- Standardize string casing for names
        TRIM(first_name) AS first_name,
        TRIM(last_name) AS last_name,
        
        -- Combine first and last name into a convenient full_name helper attribute
        TRIM(first_name) || ' ' || TRIM(last_name) AS customer_full_name,
        
        -- Clean and lower email addresses for accurate unique identity matching
        LOWER(TRIM(email)) AS email_address,
        
        -- Standardize phone numbers
        TRIM(phone) AS phone_number,
        
        -- Cast signup_date to DATE type
        CAST(signup_date AS DATE) AS customer_signed_up_at
    FROM source
)

SELECT * FROM renamed