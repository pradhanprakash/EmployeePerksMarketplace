-- Grain: one row per member per period in which the member belonged to one employer (rule 5).
-- Built from the members change log ordered by LSN. Each change opens a period that lasts until the
-- member's next change (valid_to exclusive, NULL = current). Consecutive changes that keep the same
-- employer (email or status edits) are merged into one period.
--
-- Deleted members keep their history: the delete row closes nothing, it only marks the member as
-- deleted from that moment, and the member keeps the employer they had when deleted.
with changes as (
    select
        member_id,
        lsn,
        updated_at as changed_at,
        -- a delete row may not carry the employer; fall back to the last known one
        coalesce(
            employer_id,
            last_value(employer_id ignore nulls) over (
                partition by member_id order by lsn rows between unbounded preceding and 1 preceding
            )
        ) as employer_id,
        is_delete
    from {{ ref('stg_members_cdc') }}
),

islands as (
    -- start a new period whenever the employer or the deleted flag changes
    select
        *,
        case
            when lag(employer_id) over (partition by member_id order by lsn) is not distinct from employer_id
                and lag(is_delete) over (partition by member_id order by lsn) = is_delete
                then 0
            else 1
        end as is_period_start
    from changes
),

numbered as (
    select
        *,
        sum(is_period_start) over (partition by member_id order by lsn) as period_number
    from islands
),

periods as (
    select
        member_id,
        period_number,
        any_value(employer_id) as employer_id,
        bool_or(is_delete) as is_deleted,
        min(changed_at) as valid_from,
        min(lsn) as first_lsn
    from numbered
    group by member_id, period_number
)

select
    {{ dbt_utils.generate_surrogate_key(['member_id', 'first_lsn']) }} as member_employer_period_id,
    member_id,
    employer_id,
    is_deleted,
    valid_from,
    lead(valid_from) over (partition by member_id order by first_lsn) as valid_to,
    first_lsn
from periods
