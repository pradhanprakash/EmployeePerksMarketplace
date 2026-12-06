-- Business rule 12: conversion rate = attributed orders that are not reversed / valid clicks by members,
-- grouped by the plan tier of the member's employer at the time of the click.
-- Recomputes every (click month, plan tier) row of mkt_conversion_by_tier_monthly from fct_clicks,
-- fct_orders and the two history models, and returns every row where the clicks, the orders or the rate
-- differ, or that exists on only one side.
with valid_member_clicks as (
    select
        c.event_id,
        cast(date_trunc('month', c.clicked_at) as date) as click_month,
        coalesce(t.plan_tier, 'unknown') as plan_tier
    from {{ ref('fct_clicks') }} as c
    left join {{ ref('int_member_employer_history') }} as e
        on c.member_id = e.member_id
        and {{ is_valid_at('c.clicked_at', 'e') }}
    left join {{ ref('int_employer_plan_tier_history') }} as t
        on e.employer_id = t.employer_id
        and {{ is_valid_at('c.clicked_at', 't') }}
    where
        c.is_valid
        and c.member_id is not null
        and not c.is_bot
        and c.is_offer_known
),

converted_orders as (
    select
        v.click_month,
        v.plan_tier,
        count(*) as orders
    from {{ ref('fct_orders') }} as o
    inner join valid_member_clicks as v
        on o.attributed_click_id = v.event_id
    where o.order_status <> 'reversed'
    group by v.click_month, v.plan_tier
),

expected as (
    select
        v.click_month,
        v.plan_tier,
        count(*) as valid_member_clicks,
        coalesce(any_value(co.orders), 0) as converted_orders
    from valid_member_clicks as v
    left join converted_orders as co
        on v.click_month = co.click_month
        and v.plan_tier = co.plan_tier
    group by v.click_month, v.plan_tier
)

select
    coalesce(e.click_month, m.click_month) as click_month,
    coalesce(e.plan_tier, m.plan_tier) as plan_tier,
    e.valid_member_clicks as expected_clicks,
    m.valid_member_clicks as mart_clicks,
    e.converted_orders as expected_orders,
    m.converted_orders as mart_orders,
    m.conversion_rate as mart_rate
from expected as e
full outer join {{ ref('mkt_conversion_by_tier_monthly') }} as m
    on e.click_month = m.click_month
    and e.plan_tier = m.plan_tier
where
    e.click_month is null
    or m.click_month is null
    or e.valid_member_clicks <> m.valid_member_clicks
    or e.converted_orders <> m.converted_orders
    or abs(m.conversion_rate - e.converted_orders / e.valid_member_clicks) > 0.000001
