-- Grain: one row per (rate_date, currency). Only the non-USD currencies the feed carries; USD
-- converts at 1 and gaps (weekends, holidays) are filled downstream with the most recent earlier rate.
with source as (
    select * from {{ source('raw', 'fx_rates') }}
),

renamed as (
    select
        try_cast({{ clean_text('rate_date') }} as date) as rate_date,
        {{ clean_code('currency') }} as currency,
        try_cast({{ clean_text('usd_per_unit') }} as decimal(18, 8)) as usd_per_unit,
        _batch_id,
        _loaded_at
    from source
)

select * from renamed
-- a re-sent rate replaces the earlier one
qualify row_number() over (partition by rate_date, currency order by _loaded_at desc, _batch_id desc) = 1
