-- Grain: one row per event_id (all event types: offer_click and offer_view).
-- The feed is at-least-once, so an event can arrive several times, in the same load or a later one.
-- Copies of an event agree on type, offer, actor and instant; they differ only in IP, timestamp format
-- and sub-second precision. The FIRST delivery wins (earliest _loaded_at), so a row never changes once
-- it has been seen and incremental models downstream can filter on _loaded_at safely.
with source as (
    select * from {{ source('raw', 'click_events') }}
),

parsed as (
    select
        {{ clean_text("payload ->> 'event_id'") }} as event_id,
        {{ clean_enum("payload ->> 'event_type'") }} as event_type,
        {{ parse_event_timestamp("payload ->> 'occurred_at'") }} as occurred_at,
        {{ clean_code("payload ->> 'offer_id'") }} as offer_id,
        {{ clean_code("payload ->> 'member_id'") }} as member_id,
        {{ clean_text("payload ->> 'anonymous_id'") }} as anonymous_id,
        {{ clean_text("payload -> 'context' ->> 'user_agent'") }} as user_agent,
        {{ clean_text("payload -> 'context' ->> 'ip'") }} as ip_address,
        payload ->> 'occurred_at' as occurred_at_raw,
        _batch_id,
        _loaded_at,
        cast(payload as varchar) as payload_text
    from source
),

deduplicated as (
    select
        *,
        count(*) over (partition by event_id) as delivery_count
    from parsed
    where event_id is not null
    qualify row_number() over (
        partition by event_id
        -- payload_text only breaks ties between copies delivered in the same load, deterministically
        order by _loaded_at, _batch_id, payload_text
    ) = 1
)

select
    event_id,
    event_type,
    occurred_at,
    cast(occurred_at as date) as occurred_date,
    offer_id,
    member_id,
    anonymous_id,
    -- the actor for the bot rule: the member when known, otherwise the anonymous visitor
    coalesce(member_id, anonymous_id) as actor_id,
    case when member_id is not null then 'member' when anonymous_id is not null then 'anonymous' end as actor_type,
    user_agent,
    ip_address,
    occurred_at_raw,
    delivery_count,
    _batch_id,
    _loaded_at
from deduplicated
