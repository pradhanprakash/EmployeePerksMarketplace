{{ config(severity='warn') }}
-- Business rule 9 allows "the most recent earlier rate" when the purchase date has none, but says nothing
-- about how old that rate may be. Weekends and holidays leave gaps of up to 3 days in this data. A gap of more
-- than 7 days means the FX feed stopped, and the order is converted with a stale rate: warn, so someone looks.
with orders as (
    select
        order_id,
        currency,
        purchased_date
    from {{ ref('fct_orders') }}
    where currency <> 'USD'
),

latest_rate_on_or_before as (
    select
        o.order_id,
        o.currency,
        o.purchased_date,
        r.rate_date
    from orders as o
    inner join {{ ref('stg_fx_rates') }} as r
        on o.currency = r.currency
        and o.purchased_date >= r.rate_date
    qualify row_number() over (partition by o.order_id order by r.rate_date desc) = 1
)

select
    order_id,
    currency,
    purchased_date,
    rate_date,
    purchased_date - rate_date as days_since_rate
from latest_rate_on_or_before
where purchased_date - rate_date > 7
