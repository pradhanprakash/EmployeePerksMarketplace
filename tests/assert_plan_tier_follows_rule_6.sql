-- Business rule 6: an employer's plan tier at a point in time comes from its contracts. A contract applies
-- from effective_from (inclusive) to effective_to (exclusive, empty = still active); where contracts overlap,
-- the one with the later effective_from wins.
-- Recomputes the tier straight from stg_employer_contracts, without int_employer_plan_tier_history, at
-- every instant where it can change (each contract's start and end, where the inclusive / exclusive edges
-- are) and at every order's purchased_at. Returns every point where the history model, or the tier stamped
-- on fct_orders, disagrees.
with contracts as (
    select
        contract_id,
        employer_id,
        plan_tier,
        cast(effective_from as timestamp) as starts_at,
        cast(effective_to as timestamp) as ends_at
    from {{ ref('stg_employer_contracts') }}
),

checkpoints as (
    select
        employer_id,
        starts_at as checked_at,
        'contract start' as checkpoint_type,
        cast(null as varchar) as order_id,
        cast(null as varchar) as stamped_tier
    from contracts
    union all
    select
        employer_id,
        ends_at as checked_at,
        'contract end' as checkpoint_type,
        cast(null as varchar) as order_id,
        cast(null as varchar) as stamped_tier
    from contracts
    where ends_at is not null
    union all
    select
        employer_id,
        purchased_at as checked_at,
        'order' as checkpoint_type,
        order_id,
        plan_tier as stamped_tier
    from {{ ref('fct_orders') }}
),

numbered_checkpoints as (
    select
        *,
        row_number() over (order by employer_id, checked_at, checkpoint_type, order_id) as checkpoint_id
    from checkpoints
),

expected as (
    select
        cp.employer_id,
        cp.checked_at,
        cp.checkpoint_type,
        cp.order_id,
        cp.stamped_tier,
        c.plan_tier as expected_tier
    from numbered_checkpoints as cp
    left join contracts as c
        on cp.employer_id = c.employer_id
        and cp.checked_at >= c.starts_at
        and (c.ends_at is null or cp.checked_at < c.ends_at)
    qualify row_number() over (partition by cp.checkpoint_id order by c.starts_at desc, c.contract_id desc) = 1
)

select
    e.employer_id,
    e.checked_at,
    e.checkpoint_type,
    e.order_id,
    e.expected_tier,
    h.plan_tier as history_tier,
    e.stamped_tier
from expected as e
left join {{ ref('int_employer_plan_tier_history') }} as h
    on e.employer_id = h.employer_id
    and {{ is_valid_at('e.checked_at', 'h') }}
where
    h.plan_tier is distinct from e.expected_tier
    or (e.checkpoint_type = 'order' and e.stamped_tier is distinct from e.expected_tier)
