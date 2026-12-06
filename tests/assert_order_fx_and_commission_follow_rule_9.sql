-- Business rule 9: commission comes from the offer, either a rate of the sale amount in USD or a flat USD
-- amount per order. The sale amount converts with the rate for the UTC date of purchased_at, or the most
-- recent earlier rate when that date has none; USD converts at 1.
-- Recomputes the rate, the USD amount and the commission of every order straight from the staged FX rates
-- and offers, without int_fx_rates_daily, and returns every order that disagrees by more than 0.0001.
with orders as (
    select
        order_id,
        offer_id,
        currency,
        purchased_date,
        sale_amount,
        usd_per_unit,
        sale_amount_usd,
        order_commission_usd
    from {{ ref('fct_orders') }}
),

latest_rate_on_or_before as (
    select
        o.order_id,
        r.rate_date,
        r.usd_per_unit
    from orders as o
    inner join {{ ref('stg_fx_rates') }} as r
        on o.currency = r.currency
        and o.purchased_date >= r.rate_date
    qualify row_number() over (partition by o.order_id order by r.rate_date desc) = 1
),

expected as (
    select
        o.order_id,
        o.usd_per_unit,
        o.sale_amount_usd,
        o.order_commission_usd,
        off.commission_type,
        case when o.currency = 'USD' then 1 else r.usd_per_unit end as expected_usd_per_unit,
        o.sale_amount * case when o.currency = 'USD' then 1 else r.usd_per_unit end as expected_sale_amount_usd,
        case off.commission_type
            when 'rate'
                then o.sale_amount * case when o.currency = 'USD' then 1 else r.usd_per_unit end * off.commission_rate
            when 'flat' then off.commission_flat_amount
        end as expected_commission_usd
    from orders as o
    left join latest_rate_on_or_before as r
        on o.order_id = r.order_id
    left join {{ ref('stg_offers') }} as off
        on o.offer_id = off.offer_id
)

select *
from expected
where
    expected_usd_per_unit is null
    or expected_commission_usd is null
    or usd_per_unit is distinct from expected_usd_per_unit
    or abs(sale_amount_usd - expected_sale_amount_usd) > 0.0001
    or abs(order_commission_usd - expected_commission_usd) > 0.0001
