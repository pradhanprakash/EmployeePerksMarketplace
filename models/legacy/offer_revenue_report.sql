-- Offer revenue report, used by Finance every month. Rebuilt on the tested core models; see
-- docs/legacy_report_audit.md for what was wrong with the previous version.
-- Grain: one row per offer and month (UTC), as before. A month appears for an offer when it has
-- orders purchased or clicks made in that month.
-- orders / sales / revenue cover approved orders only (rule 8), in USD (rule 9). revenue is net of the
-- employer share (rule 10); gross_commission and employer_share show how it is made up.
-- clicks are valid clicks (rules 2-4) made in that month.
with order_months as (
    select
        offer_id,
        purchased_month as month,
        approved_orders as orders,
        approved_sales_usd as sales,
        gross_commission_usd as gross_commission,
        employer_share_usd as employer_share,
        net_revenue_usd as revenue
    from {{ ref('fin_offer_revenue_monthly') }}
),

click_months as (
    select
        offer_id,
        date_trunc('month', click_date)::date as month,
        sum(valid_clicks) as clicks
    from {{ ref('mkt_offer_clicks_daily') }}
    where offer_id is not null
    group by all
),

offer_months as (
    select
        offer_id,
        month
    from order_months
    union
    select
        offer_id,
        month
    from click_months
)

select
    m.offer_id as offer,
    o.merchant_name as merchant,
    strftime(m.month, '%Y-%m') as month,
    coalesce(om.orders, 0) as orders,
    round(coalesce(om.sales, 0), 2) as sales,
    round(coalesce(om.gross_commission, 0), 2) as gross_commission,
    round(coalesce(om.employer_share, 0), 2) as employer_share,
    round(coalesce(om.revenue, 0), 2) as revenue,
    coalesce(cm.clicks, 0) as clicks
from offer_months as m
inner join {{ ref('stg_offers') }} as o on m.offer_id = o.offer_id
left join order_months as om on m.offer_id = om.offer_id and m.month = om.month
left join click_months as cm on m.offer_id = cm.offer_id and m.month = cm.month
