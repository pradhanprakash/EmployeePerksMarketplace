{#-
    Parse an event timestamp that can arrive in any of the formats seen in the click feed, and return a
    naive TIMESTAMP in UTC (business rule 1: all reporting is in UTC).

    Accepted inputs (text; pass `payload ->> 'field'` for JSON numbers too):
      - epoch milliseconds          1767228267138
      - ISO 8601, Zulu              2026-01-01T00:00:06.534Z
      - ISO 8601, with offset       2025-12-31T16:20:57.412-08:00 / +05:30 / +0530
      - zone-less date and time     2026-01-01 00:10:22  or  2026-01-01T00:10:22(.123)   -> read as UTC

    Anything else returns NULL rather than failing the run, so a new format shows up as a not_null test
    failure on the staging column instead of a broken pipeline.
-#}
{% macro parse_event_timestamp(value) -%}
    {{ return(adapter.dispatch('parse_event_timestamp')(value)) }}
{%- endmacro %}

{% macro default__parse_event_timestamp(value) -%}
    {%- set v = "nullif(trim(cast(" ~ value ~ " as varchar)), '')" -%}
    (case
        when regexp_full_match({{ v }}, '\d{12,14}')
            then make_timestamp(cast({{ v }} as bigint) * 1000)
        when regexp_matches({{ v }}, '(Z|z|[+-]\d{2}:?\d{2})$')
            then timezone('UTC', try_cast({{ v }} as timestamptz))
        else try_cast({{ v }} as timestamp)
    end)
{%- endmacro %}
