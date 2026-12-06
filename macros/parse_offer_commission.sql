{#-
    Normalise an offer's commission into one shape, whatever the merchant API sent.

    The offers feed has carried commission in five ways:
      batch 1 `commission`:
        - a JSON number holding a decimal rate          0.06            -> rate 0.06
        - a JSON string holding a percentage            "8%"            -> rate 0.08
        - an object with a flat amount                  {"type": "flat", "amount": 2, "currency": "USD"}
      batch 2:
        - `commission_rate`, a decimal rate             0.08
        - `commission_flat_usd`, a flat USD amount      2

    `field` selects the output column:
      'type'           'rate' or 'flat'
      'rate'           commission as a fraction of the sale amount (rate offers only)
      'flat_amount'    flat commission per order (flat offers only)
      'flat_currency'  currency of the flat amount (flat offers only)
-#}
{% macro parse_offer_commission(payload, field) -%}
    {%- set c = payload ~ " -> 'commission'" -%}
    {%- set c_text = "trim(" ~ payload ~ " ->> 'commission')" -%}
    {%- set is_flat_object = "json_type(" ~ c ~ ") = 'OBJECT' and lower(" ~ c ~ " ->> 'type') = 'flat'" -%}
    {%- set has_flat_usd = "(" ~ payload ~ " ->> 'commission_flat_usd') is not null" -%}

    {%- if field == 'type' -%}
        (case
            when {{ is_flat_object }} or {{ has_flat_usd }} then 'flat'
            when ({{ payload }} ->> 'commission_rate') is not null
              or (json_type({{ c }}) <> 'OBJECT' and {{ c_text }} is not null) then 'rate'
        end)
    {%- elif field == 'rate' -%}
        (case
            when ({{ payload }} ->> 'commission_rate') is not null
                then try_cast({{ payload }} ->> 'commission_rate' as decimal(9, 6))
            when json_type({{ c }}) = 'OBJECT' then null
            when {{ c_text }} like '%\%%' escape '\'
                then try_cast(replace({{ c_text }}, '%', '') as decimal(9, 6)) / 100
            else try_cast({{ c_text }} as decimal(9, 6))
        end)
    {%- elif field == 'flat_amount' -%}
        (case
            when {{ has_flat_usd }}
                then try_cast({{ payload }} ->> 'commission_flat_usd' as decimal(18, 2))
            when {{ is_flat_object }}
                then try_cast({{ c }} ->> 'amount' as decimal(18, 2))
        end)
    {%- elif field == 'flat_currency' -%}
        (case
            when {{ has_flat_usd }} then 'USD'
            when {{ is_flat_object }} then upper(trim({{ c }} ->> 'currency'))
        end)
    {%- else -%}
        {{ exceptions.raise_compiler_error("parse_offer_commission: unknown field '" ~ field ~ "'") }}
    {%- endif -%}
{%- endmacro %}
