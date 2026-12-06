{{ config(materialized='view') }}
-- Grain: one row per order (order_id), taken from the order's most recent row in the affiliate feed
-- (rule 8: an order's status is the status on its latest row by reported_at; ties broken by the higher
-- transaction_id so the result is deterministic). The feed repeats the order's attributes on every
-- row, so they come from that same latest row.
select
    order_id,
    transaction_id as latest_transaction_id,
    member_id,
    offer_id,
    click_id,
    purchased_at,
    purchased_date,
    order_status,
    sale_amount,
    currency,
    min(reported_at) over (partition by order_id) as first_reported_at,
    reported_at as last_reported_at,
    count(*) over (partition by order_id) as status_change_count,
    -- when the order's newest feed row was loaded: the watermark of the incremental fct_orders
    max(_loaded_at) over (partition by order_id) as _loaded_at
from {{ ref('stg_affiliate_transactions') }}
qualify row_number() over (
    partition by order_id
    order by reported_at desc, transaction_id desc
) = 1
