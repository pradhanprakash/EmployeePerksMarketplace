-- Grain: one row per click month (UTC) and plan tier at the time of the click. Answers Q3.
-- Rule 12: attributed orders that are not reversed / valid clicks by members, grouped by the plan tier
-- of the member's employer at the time of the click (rules 5 and 6).
-- The numerator only counts orders whose attributed click is itself a valid member click, so the rate
-- compares like with like. Tier is looked up here, not stored on fct_clicks, because late CDC or contract
-- changes would otherwise leave stale tiers on already-loaded incremental rows.
with valid_member_clicks as (
    select
        c.event_id,
        date_trunc('month', c.clicked_at)::date as click_month,
        coalesce(t.plan_tier, 'unknown') as plan_tier
    from {{ ref('fct_clicks') }} as c
    left join {{ ref('int_member_employer_history') }} as e
        on c.member_id = e.member_id
        and {{ is_valid_at('c.clicked_at', 'e') }}
    left join {{ ref('int_employer_plan_tier_history') }} as t
        on e.employer_id = t.employer_id
        and {{ is_valid_at('c.clicked_at', 't') }}
    where c.is_valid
        and c.member_id is not null
),

converted as (
    select
        attributed_click_id,
        count(*) as orders
    from {{ ref('fct_orders') }}
    where attributed_click_id is not null
        and order_status <> 'reversed'
    group by attributed_click_id
)

select
    c.click_month,
    c.plan_tier,
    count(*) as valid_member_clicks,
    coalesce(sum(o.orders), 0) as converted_orders,
    coalesce(sum(o.orders), 0) / count(*) as conversion_rate
from valid_member_clicks as c
left join converted as o on c.event_id = o.attributed_click_id
group by c.click_month, c.plan_tier
