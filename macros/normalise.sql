{#- Small cleaning helpers shared by the staging models. -#}

{#- Trim a text column and turn empty strings into NULL. -#}
{% macro clean_text(column) -%}
    nullif(trim({{ column }}), '')
{%- endmacro %}

{#- Trim and upper-case a code (currency, country, ids): 'cad ' -> 'CAD'. -#}
{% macro clean_code(column) -%}
    upper(nullif(trim({{ column }}), ''))
{%- endmacro %}

{#- Trim and lower-case an enum value (status, plan tier, event type): ' Approved' -> 'approved'. -#}
{% macro clean_enum(column) -%}
    lower(nullif(trim({{ column }}), ''))
{%- endmacro %}

{#- Parse a money amount held as text, allowing a ',' thousands separator: '1,363.02' -> 1363.02. -#}
{% macro parse_amount(column, precision=18, scale=2) -%}
    try_cast(replace(nullif(trim({{ column }}), ''), ',', '') as decimal({{ precision }}, {{ scale }}))
{%- endmacro %}

{#-
    Hash an email address so it can be matched without being stored. The address is cleaned first
    (trimmed, lower-cased) so ' Ana@X.com' and 'ana@x.com' hash alike. '+N' aliases are kept: they
    are different addresses as far as the source system is concerned.
-#}
{% macro hash_email(column) -%}
    md5(lower(nullif(trim({{ column }}), '')))
{%- endmacro %}
