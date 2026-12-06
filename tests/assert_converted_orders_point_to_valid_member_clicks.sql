{{ config(severity='warn') }}
-- Business rule 12 counts attributed orders that are not reversed against valid clicks by members. An order
-- attributed through click_id to a click that is a bot click, has an unknown offer or has no member is
-- attributed (rule 11) but cannot be counted against any valid member click, so it silently drops out of
-- the conversion rate. None do on this data; warn if one ever does, so the numerator can be reviewed.
-- Clicks the feed has not delivered yet are left to the relationships test on attributed_click_id.
select
    o.order_id,
    o.attributed_click_id,
    o.attribution_method,
    c.is_bot,
    c.is_offer_known,
    c.member_id
from {{ ref('fct_orders') }} as o
inner join {{ ref('fct_clicks') }} as c
    on o.attributed_click_id = c.event_id
where
    o.order_status <> 'reversed'
    and (not c.is_valid or c.member_id is null)
