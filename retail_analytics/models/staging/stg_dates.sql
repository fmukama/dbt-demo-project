-- Extract raw calendar records from the raw dates table
WITH source AS (
    SELECT * FROM {{ source('retail_raw', 'dates') }}
),

renamed AS (
    SELECT
        -- Primary key date identifier
        CAST(date_key AS DATE) AS date_day,
        
        -- Extract date part dimensions for BI filtering and grouping
        CAST(year AS INT) AS calendar_year,
        CAST(quarter AS INT) AS calendar_quarter,
        CAST(month AS INT) AS calendar_month,
        
        -- Clean day name string (e.g., 'Monday')
        TRIM(day_of_week) AS day_of_week_name,
        
        -- Preserve boolean flag for weekend categorization
        is_weekend AS is_weekend_flag
    FROM source
)

SELECT * FROM renamed