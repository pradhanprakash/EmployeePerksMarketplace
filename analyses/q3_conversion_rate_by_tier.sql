-- Q3. Conversion rate by plan tier for clicks in January to March 2026 (rule 12). Numerator and
-- denominator are summed over the three months before dividing.
select
    plan_tier,
    sum(valid_member_clicks) as valid_member_clicks,
    sum(converted_orders) as converted_orders,
    round(100.0 * sum(converted_orders) / sum(valid_member_clicks), 2) as conversion_rate_pct
from {{ ref('mkt_conversion_by_tier_monthly') }}
where click_month between date '2026-01-01' and date '2026-03-01'
group by plan_tier
order by plan_tier
