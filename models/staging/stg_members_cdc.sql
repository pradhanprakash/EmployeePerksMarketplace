-- Grain: one row per change event (_lsn) in the members change log.
-- Kept as a log, not collapsed to current state: business rule 5 needs every member's employer over
-- time, including members that were later deleted. Email is PII: only an md5 hash of the cleaned
-- address is carried, so members can still be matched on email without exposing it.
with source as (
    select * from {{ source('raw', 'members_cdc') }}
),

renamed as (
    select
        try_cast({{ clean_text('_lsn') }} as bigint) as lsn,
        {{ clean_code('_op') }} as operation,
        {{ clean_code('member_id') }} as member_id,
        {{ clean_code('employer_id') }} as employer_id,
        {{ hash_email('email') }} as email_hash,
        {{ clean_code('country') }} as country_code,
        {{ clean_enum('status') }} as member_status,
        try_cast({{ clean_text('created_at') }} as timestamp) as created_at,
        try_cast({{ clean_text('updated_at') }} as timestamp) as updated_at,
        _batch_id,
        _loaded_at
    from source
)

select
    *,
    operation = 'D' as is_delete
from renamed
-- the same LSN delivered twice is the same change; keep the first delivery
qualify row_number() over (partition by lsn order by _loaded_at, _batch_id) = 1
