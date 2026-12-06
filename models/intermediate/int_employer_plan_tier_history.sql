-- Grain: one row per employer per period with one plan tier (rule 6), with no overlaps.
-- Contracts can overlap; where they do, the contract with the later effective_from wins (ties: the
-- higher contract_id, so the result is deterministic). The timeline is cut at every contract start and
-- end, each slice takes the winning contract, and consecutive slices of the same contract are merged.
-- valid_from / valid_to are timestamps at UTC midnight; valid_to is exclusive and NULL while open.
-- An employer has no row (no tier) for any time that no contract covers.
with contracts as (
    select
        contract_id,
        employer_id,
        plan_tier,
        effective_from,
        effective_to
    from {{ ref('stg_employer_contracts') }}
),

boundaries as (
    select
        employer_id,
        effective_from as boundary
    from contracts
    union
    select
        employer_id,
        effective_to
    from contracts
    where effective_to is not null
),

slices as (
    select
        employer_id,
        boundary as slice_from,
        lead(boundary) over (partition by employer_id order by boundary) as slice_to
    from boundaries
),

winning as (
    select
        s.employer_id,
        s.slice_from,
        s.slice_to,
        c.contract_id,
        c.plan_tier
    from slices as s
    inner join contracts as c
        on s.employer_id = c.employer_id
        and s.slice_from >= c.effective_from
        and (c.effective_to is null or s.slice_from < c.effective_to)
    qualify
        row_number() over (partition by s.employer_id, s.slice_from order by c.effective_from desc, c.contract_id desc)
        = 1
),

islands as (
    select
        *,
        case
            when lag(contract_id) over (partition by employer_id order by slice_from) = contract_id
                and lag(slice_to) over (partition by employer_id order by slice_from) = slice_from
                then 0
            else 1
        end as is_period_start
    from winning
),

numbered as (
    select
        *,
        sum(is_period_start) over (partition by employer_id order by slice_from) as period_number
    from islands
)

select
    {{ dbt_utils.generate_surrogate_key(['employer_id', 'min(slice_from)']) }} as plan_tier_period_id,
    employer_id,
    contract_id,
    plan_tier,
    cast(min(slice_from) as timestamp) as valid_from,
    -- a NULL slice_to (open-ended) must stay NULL, so max() alone is not enough
    cast(case when count(slice_to) = count(*) then max(slice_to) end as timestamp) as valid_to
from numbered
group by employer_id, contract_id, plan_tier, period_number
