{#-
    Fails for every pair of rows in the same partition whose half-open intervals [valid_from, valid_to)
    overlap. A NULL valid_to means "open-ended". Built-in and dbt_utils tests compare rows one at a time
    or check a key for uniqueness; neither can see that two different rows claim the same moment, which
    is exactly the bug that would double-count an order's employer or plan tier.

        data_tests:
          - no_overlapping_intervals:
              arguments: {partition_by: member_id, valid_from: valid_from, valid_to: valid_to}
-#}
{% test no_overlapping_intervals(model, partition_by, valid_from='valid_from', valid_to='valid_to') %}

with intervals as (
    select
        {{ partition_by }} as partition_key,
        {{ valid_from }} as interval_from,
        coalesce({{ valid_to }}, cast('9999-12-31' as timestamp)) as interval_to,
        row_number() over (partition by {{ partition_by }} order by {{ valid_from }}) as interval_number
    from {{ model }}
)

select
    a.partition_key,
    a.interval_from as first_from,
    a.interval_to as first_to,
    b.interval_from as second_from,
    b.interval_to as second_to
from intervals as a
inner join intervals as b
    on a.partition_key = b.partition_key
    and a.interval_number < b.interval_number
    and a.interval_from < b.interval_to
    and b.interval_from < a.interval_to

{% endtest %}
