-- Grain: one row per (rate_date, currency) for every calendar day from the first rate to today, for
-- every currency including USD (rate 1). Rule 9: a day without a published rate (weekends, holidays,
-- a late feed) uses the most recent earlier rate; `is_filled` says when that happened.
with rates as (
    select
        rate_date,
        currency,
        usd_per_unit
    from {{ ref('stg_fx_rates') }}
),

days as (
    select cast(day as date) as rate_date
    from range(
            (select min(rate_date) from rates),
            greatest((select max(rate_date) from rates), current_date) + 1,
            interval 1 day
        ) as t (day)
),

currencies as (
    select distinct currency from rates
),

grid as (
    select
        d.rate_date,
        c.currency
    from days as d
    cross join currencies as c
),

filled as (
    select
        g.rate_date,
        g.currency,
        r.rate_date as source_rate_date,
        r.usd_per_unit
    from grid as g
    asof left join rates as r
        on g.currency = r.currency
        and g.rate_date >= r.rate_date
)

select
    rate_date,
    currency,
    usd_per_unit,
    source_rate_date,
    source_rate_date <> rate_date as is_filled
from filled

union all

select
    rate_date,
    'USD' as currency,
    cast(1 as decimal(18, 8)) as usd_per_unit,
    rate_date as source_rate_date,
    false as is_filled
from days
