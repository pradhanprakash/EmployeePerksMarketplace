-- Grain: one row per offer_id, the newest version from the full extracts.
-- Reads both document shapes (batch 1 nested `merchant` + `commission`; batch 2 flat `merchant_*` +
-- `commission_rate` / `commission_flat_usd`) and normalises commission into type + rate / flat amount.
with source as (
    select * from {{ source('raw', 'offers') }}
),

parsed as (
    select
        {{ clean_code("payload ->> 'offer_id'") }} as offer_id,
        {{ clean_code("coalesce(payload -> 'merchant' ->> 'id', payload ->> 'merchant_id')") }} as merchant_id,
        {{ clean_text("coalesce(payload -> 'merchant' ->> 'name', payload ->> 'merchant_name')") }} as merchant_name,
        {{ clean_enum("payload ->> 'category'") }} as category,
        {{ parse_offer_commission('payload', 'type') }} as commission_type,
        {{ parse_offer_commission('payload', 'rate') }} as commission_rate,
        {{ parse_offer_commission('payload', 'flat_amount') }} as commission_flat_amount,
        {{ parse_offer_commission('payload', 'flat_currency') }} as commission_flat_currency,
        try_cast(payload ->> 'is_active' as boolean) as is_active,
        {{ parse_event_timestamp("payload ->> 'updated_at'") }} as source_updated_at,
        {{ is_in_latest_extract(source('raw', 'offers')) }} as is_in_latest_extract,
        _batch_id,
        _loaded_at
    from source
    where {{ clean_text("payload ->> 'offer_id'") }} is not null
)

select * from parsed
{{ keep_latest_version('offer_id') }}
