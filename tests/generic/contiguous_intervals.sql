{#-
    Fails for every row whose valid_to does not equal the next row's valid_from in the same partition
    (a gap or an overlap), and for every partition that has more or fewer than one open-ended row
    (valid_to NULL). Use it on histories that must cover all time from their first row onwards, like a
    member's employer: a gap would leave orders in that gap without an employer and a plan tier.
-#}
{% test contiguous_intervals(model, partition_by, valid_from='valid_from', valid_to='valid_to') %}

with ordered as (
    select
        {{ partition_by }} as partition_key,
        {{ valid_from }} as interval_from,
        {{ valid_to }} as interval_to,
        lead({{ valid_from }}) over (partition by {{ partition_by }} order by {{ valid_from }}) as next_from
    from {{ model }}
),

broken_links as (
    select partition_key, interval_from, interval_to, next_from, 'gap or overlap' as problem
    from ordered
    where next_from is not null
        and (interval_to is null or interval_to <> next_from)
),

bad_open_ends as (
    select partition_key, null as interval_from, null as interval_to, null as next_from,
        'open-ended rows: ' || count(*) filter (where interval_to is null) as problem
    from ordered
    group by partition_key
    having count(*) filter (where interval_to is null) <> 1
)

select * from broken_links
union all
select * from bad_open_ends

{% endtest %}
