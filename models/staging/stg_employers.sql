-- Grain: one row per employer_id, the newest version from the full extracts.
with source as (
    select * from {{ source('raw', 'employers') }}
),

renamed as (
    select
        {{ clean_code('employer_id') }} as employer_id,
        {{ clean_text('employer_name') }} as employer_name,
        {{ clean_code('country') }} as country_code,
        try_cast(created_at as timestamp) as created_at,
        {{ is_in_latest_extract(source('raw', 'employers')) }} as is_in_latest_extract,
        _batch_id,
        _loaded_at
    from source
    where {{ clean_text('employer_id') }} is not null
)

select * from renamed
{{ keep_latest_version('employer_id') }}
