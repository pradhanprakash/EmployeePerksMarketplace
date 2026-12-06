-- Grain: one row per offer_id and click date (UTC). Answers Q2 when summed over a month.
-- Every deduplicated click is counted once, split into valid, bot and invalid-offer clicks.
with clicks as (
    select * from {{ ref('fct_clicks') }}
)

select
    offer_id,
    cast(clicked_at as date) as click_date,
    count(*) as clicks,
    count(*) filter (where is_valid) as valid_clicks,
    count(*) filter (where is_valid and member_id is not null) as valid_member_clicks,
    count(*) filter (where is_bot) as bot_clicks,
    count(*) filter (where is_bot and bot_reason = 'user_agent') as bot_clicks_user_agent,
    count(*) filter (where is_bot and bot_reason = 'click_rate') as bot_clicks_click_rate
from clicks
group by offer_id, cast(clicked_at as date)
