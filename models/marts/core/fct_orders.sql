{{
    config(
        materialized='incremental',
        unique_key='order_id',
        incremental_strategy='delete+insert',
        on_schema_change='fail'
    )
}}
-- depends_on: {{ ref('stg_click_events') }}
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
--
-- Incremental strategy (delete+insert on order_id). An order is reprocessed when anything it depends
-- on changed since the last run:
--   1. its transactions: a feed row loaded after the watermark (max _loaded_at of the stored orders);
--   2. its attribution: the member has a click loaded after the watermark (a new click can be the new
--      last valid click, or push an old minute over the bot threshold), for orders without click_id;
--   3. its lookups: the FX rate, employer, plan tier, employer share or offer commission that the
--      stored row used differs from today's. Offers and contracts arrive as full extracts with no
--      usable watermark, and FX / CDC can be re-sent or arrive late, so the cheap point-in-time lookups
--      are re-run for every order and compared with what is stored.

with orders as (
    select * from {{ ref('int_orders_latest_status') }}
),

lookups as (
    -- every input of an order that does not come from the affiliate feed, except attribution
    select
        o.order_id,
        fx.usd_per_unit,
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

{% if is_incremental() %}

watermark as (
    -- an empty target (first run after `--empty`) means "everything is new"
    select coalesce(max(_loaded_at), timestamp '1900-01-01') as loaded_at from {{ this }}
),

orders_to_process as (
    -- 1. new or changed feed rows
    select o.order_id
    from orders as o
    where o._loaded_at > (select w.loaded_at from watermark as w)

    union

    -- 2. members with new clicks: attribution may change
    select o.order_id
    from orders as o
    where o.click_id is null
        and o.member_id in (
            select e.member_id
            from {{ ref('stg_click_events') }} as e
            where e._loaded_at > (select w.loaded_at from watermark as w)
                and e.member_id is not null
        )

    union

    -- 3. lookups that differ from the stored row (or orders not stored yet)
    select l.order_id
    from lookups as l
    left join {{ this }} as t
        on l.order_id = t.order_id
    where t.order_id is null
        or l.usd_per_unit is distinct from t.usd_per_unit
        or l.employer_id is distinct from t.employer_id
        or l.plan_tier is distinct from t.plan_tier
        or l.employer_share_pct is distinct from t.employer_share_pct
        or l.commission_type is distinct from t.commission_type
        or l.commission_rate is distinct from t.commission_rate
        or l.commission_flat_amount is distinct from t.commission_flat_amount
),

{% else %}

orders_to_process as (
    select order_id from orders
),

{% endif %}

enriched as (
    select
        o.*,
        l.usd_per_unit,
        o.sale_amount * l.usd_per_unit as sale_amount_usd,
        l.employer_id,
        l.plan_tier,
        l.employer_share_pct,
        l.commission_type,
        l.commission_rate,
        l.commission_flat_amount
    from orders as o
    inner join orders_to_process as p
        on o.order_id = p.order_id
    inner join lookups as l
        on o.order_id = l.order_id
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
    a.commission_rate,
    a.commission_flat_amount,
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
    att.attribution_method,
    a._loaded_at
from amounts as a
left join {{ ref('int_order_attribution') }} as att
    on a.order_id = att.order_id
