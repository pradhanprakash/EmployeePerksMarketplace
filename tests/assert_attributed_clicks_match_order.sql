-- Business rule 11: an order attributed through the fallback must point to a VALID click by the same
-- member on the same offer, no later than purchased_at and no earlier than the attribution window.
-- Orders with a click_id must point to a click by the same member on the same offer, before the purchase,
-- once that click has arrived (a click the feed has not delivered yet is reported by the warn-level
-- relationships test on attributed_click_id instead).
select
    o.order_id,
    o.attribution_method,
    o.attributed_click_id,
    c.member_id as click_member_id,
    o.member_id as order_member_id,
    c.offer_id as click_offer_id,
    o.offer_id as order_offer_id,
    c.clicked_at,
    o.purchased_at,
    c.is_valid
from {{ ref('fct_orders') }} as o
left join {{ ref('fct_clicks') }} as c
    on o.attributed_click_id = c.event_id
where o.attribution_method = 'last_valid_click' and c.event_id is null
    or c.event_id is not null and (
        c.member_id is distinct from o.member_id
        or c.offer_id is distinct from o.offer_id
        or c.clicked_at > o.purchased_at
        or (o.attribution_method = 'last_valid_click' and (
            not c.is_valid
            or c.clicked_at < o.purchased_at - to_days({{ var('attribution_window_days') }})
        ))
    )
