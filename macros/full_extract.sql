{#-
    Helpers for feeds that arrive as a full extract on every load (employers, employer_contracts, offers).
    Each load repeats every entity, so staging keeps the newest version of each key and flags whether
    the key was still present in the newest extract (a key missing from it was removed at the source).
-#}

{#- QUALIFY clause that keeps the newest version of each key. -#}
{% macro keep_latest_version(key) -%}
    qualify row_number() over (partition by {{ key }} order by _loaded_at desc, _batch_id desc) = 1
{%- endmacro %}

{#- True when the row came from the newest extract of the feed. Use with keep_latest_version. -#}
{% macro is_in_latest_extract(source_relation) -%}
    (_loaded_at = (select max(_loaded_at) from {{ source_relation }}))
{%- endmacro %}
