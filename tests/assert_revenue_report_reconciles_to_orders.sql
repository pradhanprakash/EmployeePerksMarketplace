-- Business rules 8-10: the Finance marts and the offer revenue report must add up to the approved orders
-- in fct_orders, month by month. Any month where they disagree by a cent or more (the report rounds each
-- row to cents, so allow half a cent per row) is returned.
with orders as (
    select
        purchased_month,
        count(*) as orders,
        sum(net_revenue_usd) as net_revenue
    from {{ ref('fct_orders') }}
    where order_status = 'approved'
    group by purchased_month
),

monthly as (
    select
        purchased_month,
        approved_orders as orders,
        net_revenue_usd as net_revenue
    from {{ ref('fin_revenue_monthly') }}
),

report as (
    select
        cast(strptime(month, '%Y-%m') as date) as purchased_month,
        sum(orders) as orders,
        sum(revenue) as net_revenue,
        count(*) as report_rows
    from {{ ref('offer_revenue_report') }}
    group by month
)

select
    o.purchased_month,
    o.orders,
    m.orders as monthly_orders,
    r.orders as report_orders,
    o.net_revenue,
    m.net_revenue as monthly_net_revenue,
    r.net_revenue as report_net_revenue
from orders as o
full outer join monthly as m on o.purchased_month = m.purchased_month
full outer join report as r on coalesce(o.purchased_month, m.purchased_month) = r.purchased_month
where coalesce(o.orders, 0) <> coalesce(m.orders, 0)
    or coalesce(o.orders, 0) <> coalesce(r.orders, 0)
    or abs(coalesce(o.net_revenue, 0) - coalesce(m.net_revenue, 0)) >= 0.01
    or abs(coalesce(o.net_revenue, 0) - coalesce(r.net_revenue, 0)) >= 0.005 * coalesce(r.report_rows, 1) + 0.01
