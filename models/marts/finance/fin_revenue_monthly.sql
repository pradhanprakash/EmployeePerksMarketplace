-- Grain: one row per purchase month (month of purchased_at, UTC). Answers Q1.
-- Rounded once, after summing the unrounded order amounts.
with orders as (
    select * from {{ ref('fct_orders') }}
    where order_status = 'approved'
)

select
    purchased_month,
    count(*) as approved_orders,
    round(sum(sale_amount_usd), 2) as approved_sales_usd,
    round(sum(commission_usd), 2) as gross_commission_usd,
    round(sum(employer_share_usd), 2) as employer_share_usd,
    round(sum(net_revenue_usd), 2) as net_revenue_usd
from orders
group by purchased_month
