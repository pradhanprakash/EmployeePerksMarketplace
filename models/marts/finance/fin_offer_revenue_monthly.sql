-- Grain: one row per offer_id and purchase month (month of purchased_at, UTC).
-- Revenue is counted on approved orders only (rule 8); amounts are in USD and not rounded, so offers
-- add up exactly to the monthly totals. Round when presenting.
with orders as (
    select * from {{ ref('fct_orders') }}
)

select
    offer_id,
    purchased_month,
    count(*) as orders,
    count(*) filter (where order_status = 'approved') as approved_orders,
    count(*) filter (where order_status = 'pending') as pending_orders,
    count(*) filter (where order_status = 'reversed') as reversed_orders,
    sum(sale_amount_usd) filter (where order_status = 'approved') as approved_sales_usd,
    sum(commission_usd) filter (where order_status = 'approved') as gross_commission_usd,
    sum(employer_share_usd) filter (where order_status = 'approved') as employer_share_usd,
    sum(net_revenue_usd) filter (where order_status = 'approved') as net_revenue_usd
from orders
group by offer_id, purchased_month
