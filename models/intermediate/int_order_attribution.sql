{{ config(materialized='view') }}
-- Grain: one row per order (order_id): the click the order is attributed to (rule 11).
--   1. the click in the order's click_id, when there is one;
--   2. otherwise the member's last valid click on the same offer in the window
--      [purchased_at - var('attribution_window_days') days, purchased_at], both ends inclusive
--      (ties on clicked_at go to the higher event_id, so the result is deterministic);
--   3. otherwise unattributed.
-- A view, so the incremental fct_orders only computes it for the orders it reprocesses.
with orders as (
    select
        order_id,
        member_id,
        offer_id,
        click_id,
        purchased_at
    from {{ ref('int_orders_latest_status') }}
),

valid_member_clicks as (
    select
        event_id,
        member_id,
        offer_id,
        clicked_at
    from {{ ref('fct_clicks') }}
    where is_valid and member_id is not null
),

last_valid_click as (
    select
        o.order_id,
        c.event_id
    from orders as o
    inner join valid_member_clicks as c
        on o.member_id = c.member_id
        and o.offer_id = c.offer_id
        and o.purchased_at >= c.clicked_at
        and c.clicked_at >= o.purchased_at - to_days({{ var('attribution_window_days') }})
    where o.click_id is null
    qualify row_number() over (partition by o.order_id order by c.clicked_at desc, c.event_id desc) = 1
)

select
    o.order_id,
    coalesce(o.click_id, l.event_id) as attributed_click_id,
    case
        when o.click_id is not null then 'click_id'
        when l.event_id is not null then 'last_valid_click'
        else 'unattributed'
    end as attribution_method
from orders as o
left join last_valid_click as l
    on o.order_id = l.order_id
