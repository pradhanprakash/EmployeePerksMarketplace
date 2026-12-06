-- Q1. Net revenue (USD, 2 decimals) per month for January to April 2026, with gross commission and
-- employer share.
select
    strftime(purchased_month, '%Y-%m') as month,
    approved_orders,
    gross_commission_usd,
    employer_share_usd,
    net_revenue_usd
from {{ ref('fin_revenue_monthly') }}
where purchased_month between date '2026-01-01' and date '2026-04-01'
order by purchased_month
