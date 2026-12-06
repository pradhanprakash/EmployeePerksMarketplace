{#-
    Business rule 3, the bot rule, in one place. Both parts are driven by project variables so the rule
    can change without editing SQL:
      - bot_user_agent_pattern  regex matched case-insensitively against the user agent
      - bot_click_threshold     distinct clicks by one actor in one UTC minute that make all of them bots
-#}

{#- True when the user agent looks like a bot. A missing user agent is not evidence of a bot. -#}
{% macro is_bot_user_agent(user_agent) -%}
    coalesce(regexp_matches({{ user_agent }}, '{{ var("bot_user_agent_pattern") }}', 'i'), false)
{%- endmacro %}

{#- True when an actor's click count in a minute reaches the bot threshold. -#}
{% macro is_bot_click_rate(clicks_in_minute) -%}
    coalesce({{ clicks_in_minute }} >= {{ var("bot_click_threshold") }}, false)
{%- endmacro %}
