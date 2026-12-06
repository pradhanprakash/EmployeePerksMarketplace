-- Offer revenue report. Written by an analyst last year and used by Finance every month.
-- Finance says the numbers "look too high" and "change when we re-run old months".
select
    o.payload ->> 'offer_id' as offer,
    o.payload -> 'merchant' ->> 'name' as merchant,
    substr(t.purchased_at, 1, 7) as month,
    count(*) as orders,
    sum(try_cast(t.sale_amount as double)) as sales,
    sum(try_cast(t.sale_amount as double) * try_cast(replace(o.payload ->> 'commission', '%', '') as double) / 100) as revenue,
    count(distinct c.payload ->> 'event_id') as clicks
from raw.affiliate_transactions t
join raw.offers o on o.payload ->> 'offer_id' = t.offer_id
left join raw.click_events c on c.payload ->> 'offer_id' = t.offer_id
where t.status in ('approved', 'pending')
group by 1, 2, 3
order by 3, 5 desc
