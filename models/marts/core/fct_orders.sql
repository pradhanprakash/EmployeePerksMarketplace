-- Grain: one row per order (order_id).
--
-- * Status (rule 8): from int_orders_latest_status, the order's most recent feed row.
-- * USD (rule 9): sale_amount converted with the rate for the UTC purchase date, or the most recent
--   earlier rate (int_fx_rates_daily does the fill; USD converts at 1).
-- * Commission (rule 9): offer rate x sale amount in USD, or the offer's flat USD amount per order.
-- * Employer share (rules 5-7, 10): the share for the plan tier of the member's employer at purchased_at.
-- * Revenue (rules 8, 10): only approved orders earn. commission_usd, employer_share_usd and
--   net_revenue_usd are 0 for any other status; order_commission_usd keeps the commission the order
--   would earn whatever its status. Revenue belongs to purchased_month.
-- * Attribution (rule 11): from int_order_attribution.

with orders as (
    select * from {{ ref('int_orders_latest_status') }}
),

enriched as (
    select
        o.*,
        fx.usd_per_unit,
        o.sale_amount * fx.usd_per_unit as sale_amount_usd,
        m.employer_id,
        p.plan_tier,
        s.employer_share_pct,
        off.commission_type,
        off.commission_rate,
        off.commission_flat_amount
    from orders as o
    left join {{ ref('int_fx_rates_daily') }} as fx
        on o.currency = fx.currency
        and o.purchased_date = fx.rate_date
    left join {{ ref('int_member_employer_history') }} as m
        on o.member_id = m.member_id
        and {{ is_valid_at('o.purchased_at', 'm') }}
    left join {{ ref('int_employer_plan_tier_history') }} as p
        on m.employer_id = p.employer_id
        and {{ is_valid_at('o.purchased_at', 'p') }}
    left join {{ ref('plan_tier_employer_shares') }} as s
        on p.plan_tier = s.plan_tier
    left join {{ ref('stg_offers') }} as off
        on o.offer_id = off.offer_id
),

amounts as (
    select
        *,
        case commission_type
            when 'rate' then round(sale_amount_usd * commission_rate, 6)
            when 'flat' then commission_flat_amount
        end as order_commission_usd,
        order_status = 'approved' as is_revenue_earning
    from enriched
)

select
    a.order_id,
    a.latest_transaction_id,
    a.member_id,
    a.employer_id,
    a.plan_tier,
    a.offer_id,
    a.purchased_at,
    a.purchased_date,
    cast(date_trunc('month', a.purchased_at) as date) as purchased_month,
    a.order_status,
    a.is_revenue_earning,
    a.first_reported_at,
    a.last_reported_at,
    a.status_change_count,
    a.sale_amount,
    a.currency,
    a.usd_per_unit,
    round(a.sale_amount_usd, 6) as sale_amount_usd,
    a.commission_type,
    a.order_commission_usd,
    a.employer_share_pct,
    case when a.is_revenue_earning then a.order_commission_usd else 0 end as commission_usd,
    case
        when a.is_revenue_earning then round(a.order_commission_usd * a.employer_share_pct, 6) else 0
    end as employer_share_usd,
    case
        when a.is_revenue_earning
            then a.order_commission_usd - round(a.order_commission_usd * a.employer_share_pct, 6)
        else 0
    end as net_revenue_usd,
    att.attributed_click_id,
    att.attribution_method
from amounts as a
left join {{ ref('int_order_attribution') }} as att
    on a.order_id = att.order_id
