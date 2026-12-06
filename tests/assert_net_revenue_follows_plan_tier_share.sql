-- Business rules 7, 8 and 10: net revenue = commission x (1 - employer share), only approved orders earn,
-- and the share used is the one for the plan tier stamped on the order. Returns every order that breaks it
-- by more than a hundredth of a cent.
select
    o.order_id,
    o.order_status,
    o.plan_tier,
    o.order_commission_usd,
    o.employer_share_usd,
    o.net_revenue_usd
from {{ ref('fct_orders') }} as o
left join {{ ref('plan_tier_employer_shares') }} as s
    on o.plan_tier = s.plan_tier
where
    (o.order_status = 'approved' and (
        s.employer_share_pct is null
        or abs(o.net_revenue_usd - o.order_commission_usd * (1 - s.employer_share_pct)) > 0.0001
        or abs(o.commission_usd - o.employer_share_usd - o.net_revenue_usd) > 0.0001
    ))
    or (o.order_status <> 'approved' and (o.commission_usd <> 0 or o.employer_share_usd <> 0 or o.net_revenue_usd <> 0))
