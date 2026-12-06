{#-
    Point-in-time lookup against a history model with a half-open validity interval
    [valid_from, valid_to), where valid_to IS NULL means "still valid". Used for "employer at a point in
    time" (rule 5) and "plan tier at a point in time" (rule 6), so both read the same way and nobody
    writes `<=` where `<` belongs.

        left join {{ ref('int_member_employer_history') }} as h
            on h.member_id = o.member_id
            and {{ is_valid_at('o.purchased_at', 'h') }}
-#}
{% macro is_valid_at(point_in_time, history_alias) -%}
    ({{ point_in_time }} >= {{ history_alias }}.valid_from
        and ({{ history_alias }}.valid_to is null or {{ point_in_time }} < {{ history_alias }}.valid_to))
{%- endmacro %}
