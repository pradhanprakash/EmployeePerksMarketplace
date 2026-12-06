{{
    config(
        materialized='incremental',
        unique_key='event_id',
        incremental_strategy='delete+insert',
        on_schema_change='fail'
    )
}}
-- Grain: one row per click (rule 2): a deduplicated `offer_click` event, keyed by event_id.
--
-- Incremental strategy (see DESIGN.md for the full write-up):
--   * Watermark: stg_click_events._loaded_at. Staging keeps the first delivery of each event, so a staged
--     row never changes once loaded and anything newer than the watermark is a click we have not seen.
--   * The bot click-rate rule looks at every click of an actor in a UTC minute. A late click can push an
--     old minute over the threshold, so every (actor, minute) touched by a new click is recomputed in
--     full, old clicks included, and replaced (delete+insert on event_id).
--   * Validity needs the offer to exist. Offers only ever get added (staging keeps every offer ever
--     seen), so clicks on an offer we did not know yet are re-checked on every run.
--   * Redelivered copies of old events carry the old _loaded_at in staging, so they change nothing here.

with clicks as (
    select
        event_id,
        offer_id,
        member_id,
        anonymous_id,
        actor_id,
        actor_type,
        occurred_at as clicked_at,
        user_agent,
        _loaded_at
    from {{ ref('stg_click_events') }}
    where event_type = 'offer_click'
),

{% if is_incremental() %}

new_clicks as (
    select c.*
    from clicks as c
    -- an empty target (first run after `--empty`, or a truncated table) means "load everything"
    where c._loaded_at > (select coalesce(max(t._loaded_at), timestamp '1900-01-01') from {{ this }} as t)
),

touched_actor_minutes as (
    select distinct
        actor_id,
        date_trunc('minute', clicked_at) as clicked_minute
    from new_clicks
    where actor_id is not null
),

clicks_in_scope as (
    -- new clicks, plus every click in a minute a new click touched
    select * from new_clicks
    union
    select c.*
    from clicks as c
    inner join touched_actor_minutes as t
        on c.actor_id = t.actor_id
        and date_trunc('minute', c.clicked_at) = t.clicked_minute
    union
    -- clicks whose offer was unknown last time: the offer may have arrived since
    select c.*
    from clicks as c
    inner join {{ this }} as f
        on c.event_id = f.event_id
        and not f.is_offer_known
),

{% else %}

clicks_in_scope as (
    select * from clicks
),

{% endif %}

actor_minutes as (
    -- click counts per (actor, minute), always over ALL clicks, not only those in scope
    select
        c.actor_id,
        date_trunc('minute', c.clicked_at) as clicked_minute,
        count(distinct c.event_id) as clicks_in_minute
    from clicks as c
    where c.actor_id in (select s.actor_id from clicks_in_scope as s)
    group by 1, 2
),

offers as (
    select offer_id from {{ ref('stg_offers') }}
),

flagged as (
    select
        s.event_id,
        s.offer_id,
        s.member_id,
        s.anonymous_id,
        s.actor_id,
        s.actor_type,
        s.clicked_at,
        cast(s.clicked_at as date) as clicked_date,
        date_trunc('minute', s.clicked_at) as clicked_minute,
        s.user_agent,
        coalesce(m.clicks_in_minute, 1) as actor_clicks_in_minute,
        {{ is_bot_user_agent('s.user_agent') }} as is_bot_user_agent,
        {{ is_bot_click_rate('m.clicks_in_minute') }} as is_bot_click_rate,
        o.offer_id is not null as is_offer_known,
        s._loaded_at
    from clicks_in_scope as s
    left join actor_minutes as m
        on s.actor_id = m.actor_id
        and date_trunc('minute', s.clicked_at) = m.clicked_minute
    left join offers as o
        on s.offer_id = o.offer_id
)

select
    event_id,
    offer_id,
    member_id,
    anonymous_id,
    actor_id,
    actor_type,
    clicked_at,
    clicked_date,
    clicked_minute,
    user_agent,
    actor_clicks_in_minute,
    is_bot_user_agent,
    is_bot_click_rate,
    is_bot_user_agent or is_bot_click_rate as is_bot,
    case
        when is_bot_user_agent and is_bot_click_rate then 'user_agent_and_click_rate'
        when is_bot_user_agent then 'user_agent'
        when is_bot_click_rate then 'click_rate'
    end as bot_reason,
    is_offer_known,
    -- rule 4: not a bot click, and the offer exists in the offers data
    not (is_bot_user_agent or is_bot_click_rate) and is_offer_known as is_valid,
    _loaded_at
from flagged
