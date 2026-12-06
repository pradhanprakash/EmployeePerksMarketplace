{#-
    For a model that keeps one row per key taken from the latest row of a history table, fails for every key
    where the model's columns do not match the source's latest row, ordered by `order_by`, or where a key
    exists on only one side. Built-in and dbt_utils tests check one table, or compare whole tables row for
    row; none can say "this row must be the newest one of many in another table". This is business rule 8
    (an order's status comes from its most recent feed row), and a wrong sort direction would pass every
    other test.

        data_tests:
          - latest_row_wins:
              arguments:
                source_model: ref('stg_affiliate_transactions')
                key: order_id
                order_by: reported_at desc, transaction_id desc
                columns: {order_status: order_status, latest_transaction_id: transaction_id}

    `columns` maps a column of the model (left) to the column of the source it must equal (right).
-#}
{% test latest_row_wins(model, source_model, key, order_by, columns) %}

with latest_source_row as (
    select
        {{ key }} as row_key,
        {%- for source_column in columns.values() %}
        {{ source_column }} as source__{{ loop.index }}{{ "," if not loop.last }}
        {%- endfor %}
    from {{ source_model }}
    qualify row_number() over (partition by {{ key }} order by {{ order_by }}) = 1
),

model_rows as (
    select
        {{ key }} as row_key,
        {%- for model_column in columns.keys() %}
        {{ model_column }} as model__{{ loop.index }}{{ "," if not loop.last }}
        {%- endfor %}
    from {{ model }}
)

select
    coalesce(m.row_key, s.row_key) as row_key,
    m.row_key is null as missing_from_model,
    s.row_key is null as missing_from_source
from model_rows as m
full outer join latest_source_row as s
    on m.row_key = s.row_key
where
    m.row_key is null
    or s.row_key is null
    {%- for _ in columns %}
    or m.model__{{ loop.index }} is distinct from s.source__{{ loop.index }}
    {%- endfor %}

{% endtest %}
