-- Grain: one row per contract_id, the newest version from the full extracts.
-- Overlapping contracts are kept as delivered; resolving them (later effective_from wins) is the job
-- of the plan tier history model.
with source as (
    select * from {{ source('raw', 'employer_contracts') }}
),

renamed as (
    select
        {{ clean_code('contract_id') }} as contract_id,
        {{ clean_code('employer_id') }} as employer_id,
        {{ clean_enum('plan_tier') }} as plan_tier,
        try_cast({{ clean_text('effective_from') }} as date) as effective_from,
        -- exclusive end; NULL while the contract is still active
        try_cast({{ clean_text('effective_to') }} as date) as effective_to,
        {{ is_in_latest_extract(source('raw', 'employer_contracts')) }} as is_in_latest_extract,
        _batch_id,
        _loaded_at
    from source
    where {{ clean_text('contract_id') }} is not null
)

select * from renamed
{{ keep_latest_version('contract_id') }}
