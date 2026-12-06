# test/fx-and-conversion-rules: tests for business rules 9 and 12

## What changed and why
A rule-by-rule check of the README's business rules found that every rule is implemented, but two had no test
that checks the rule itself:
- **Rule 9** (commission and FX): only `not_null` checks covered the USD amounts. Nothing checked that an order
  uses the rate for its purchase date, or the most recent earlier rate, or that its commission follows the
  offer.
- **Rule 12** (conversion rate): `mkt_conversion_by_tier_monthly` had only uniqueness and accepted-values tests.

Four singular tests, no model changes:

| Test | Severity | What it checks |
|---|---|---|
| `assert_order_fx_and_commission_follow_rule_9` | error | Recomputes every order's FX rate from `stg_fx_rates` (rate for the UTC purchase date, else the latest earlier one; USD = 1) without `int_fx_rates_daily`, then the USD amount and the commission from `stg_offers` (rate x USD amount, or the flat USD amount). |
| `assert_order_fx_rate_is_recent` | warn | Orders converted with a rate more than 7 days older than the purchase date. Weekends and holidays leave gaps of up to 3 days in this data; a longer gap means the FX feed stopped. |
| `assert_conversion_rate_follows_rule_12` | error | Recomputes every (click month, plan tier) row of the mart: valid member clicks, attributed non-reversed orders, and the rate. Also fails on rows that exist on one side only. |
| `assert_converted_orders_point_to_valid_member_clicks` | warn | Non-reversed orders attributed to a click that is a bot click, has an unknown offer or has no member. Rule 11 attributes them, but rule 12 can't count them against a valid member click, so they would drop out of the rate without anyone noticing. None do on this data. |

`DESIGN.md` section 6 has the new test counts.

## How I tested it
- `make ci` on a fresh warehouse: lint clean; batch 1 `dbt build` PASS=164, WARN=5, ERROR=0; batch 2 PASS=168,
  WARN=1, ERROR=0. The four new tests pass after both batches.
- Mutation check, reverted afterwards: with `int_fx_rates_daily` changed to take the previous day's rate, the
  rule 9 test failed on 809 orders. With the conversion mart changed to count only approved orders, the rule 12
  test failed on 12 rows.

## What a reviewer should look at closely
- The rule 9 test deliberately does not reuse `int_fx_rates_daily`, so a bug in the fill logic can't hide.
- The 7-day limit in `assert_order_fx_rate_is_recent` is a judgement call, not a business rule. It is a warning only.

## Left for later
- A `var` for the stale-rate limit if Finance wants a different value.
- TODO item 5 in the README (ending the FX grid at the last date needed) is still open.
