-- Q4. Orders that could not be attributed to a click, and duplicate and bot clicks removed.
-- Duplicates are counted on offer_click events only: extra deliveries of an event_id already seen.
select
    'unattributed_orders' as metric,
    count(*) as value
from {{ ref('fct_orders') }}
where attribution_method = 'unattributed'
union all
select
    'unattributed_orders_not_reversed' as metric,
    count(*) as value
from {{ ref('fct_orders') }}
where attribution_method = 'unattributed' and order_status <> 'reversed'
union all
select
    'duplicate_click_rows_removed' as metric,
    sum(delivery_count - 1) as value
from {{ ref('stg_click_events') }}
where event_type = 'offer_click'
union all
select
    'bot_clicks_removed' as metric,
    count(*) as value
from {{ ref('fct_clicks') }}
where is_bot
union all
select
    'bot_clicks_user_agent' as metric,
    count(*) as value
from {{ ref('fct_clicks') }}
where bot_reason = 'user_agent'
union all
select
    'bot_clicks_click_rate' as metric,
    count(*) as value
from {{ ref('fct_clicks') }}
where bot_reason = 'click_rate'
union all
select
    'bot_clicks_both_reasons' as metric,
    count(*) as value
from {{ ref('fct_clicks') }}
where bot_reason = 'user_agent_and_click_rate'
