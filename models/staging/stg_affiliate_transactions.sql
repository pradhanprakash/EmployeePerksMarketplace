-- Grain: one row per transaction_id, i.e. one status change of one order.
-- The network re-sends rows (identical content, same transaction_id); the first delivery wins.
-- Rolling up to one row per order (latest reported_at) is left to fct_orders.
with source as (
    select * from {{ source('raw', 'affiliate_transactions') }}
),

renamed as (
    select
        {{ clean_code('transaction_id') }} as transaction_id,
        {{ clean_code('order_id') }} as order_id,
        {{ clean_text('click_id') }} as click_id,
        {{ clean_code('member_ref') }} as member_id,
        {{ clean_code('offer_id') }} as offer_id,
        try_cast({{ clean_text('purchased_at') }} as timestamp) as purchased_at,
        {{ parse_amount('sale_amount') }} as sale_amount,
        {{ clean_code('currency') }} as currency,
        {{ clean_enum('status') }} as order_status,
        try_cast({{ clean_text('reported_at') }} as timestamp) as reported_at,
        _batch_id,
        _loaded_at
    from source
)

select
    *,
    cast(purchased_at as date) as purchased_date
from renamed
where transaction_id is not null
qualify row_number() over (partition by transaction_id order by _loaded_at, _batch_id) = 1
