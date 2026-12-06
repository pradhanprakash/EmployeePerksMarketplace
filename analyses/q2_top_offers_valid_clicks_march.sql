-- Q2. The 5 offers with the most valid clicks in March 2026 (UTC), with their click counts.
select
    c.offer_id,
    o.merchant_name,
    sum(c.valid_clicks) as valid_clicks
from {{ ref('mkt_offer_clicks_daily') }} as c
inner join {{ ref('stg_offers') }} as o on c.offer_id = o.offer_id
where c.click_date >= date '2026-03-01'
    and c.click_date < date '2026-04-01'
group by c.offer_id, o.merchant_name
order by valid_clicks desc, c.offer_id asc
limit 5
