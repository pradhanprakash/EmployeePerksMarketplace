# test/rule-6-and-8-coverage: close the gaps a mutation check found in the tests

## What changed and why
An audit of the brief's testing requirement made 23 deliberate bugs, one at a time, rebuilt both batches and
ran every test. Twenty were caught. Three were not, and the custom generic tests were weaker than the brief
asks:

1. **Rule 8 had no test.** Taking each order's *earliest* feed row instead of its latest passed every test,
   although 2,046 orders change status.
2. **Rule 6 had no test.** Letting the earlier contract win an overlap, or treating `effective_to` as
   inclusive, passed every test.
3. **The custom generic tests overlap with dbt_utils.** `no_overlapping_intervals` does what
   `dbt_utils.mutually_exclusive_ranges` does. `contiguous_intervals` adds only the "exactly one open-ended
   row" check to it.
4. Some relationships were missing, and some warn-level tests had no written reason.

This branch:
- **`latest_row_wins`**, a new custom generic test. It fails when a one-row-per-key model does not match the
  newest row of its source by a given order. dbt_utils has nothing like it. It is used on
  `int_orders_latest_status` and `fct_orders` (rule 8).
- **`assert_plan_tier_follows_rule_6`**, a singular test. It recomputes the tier from
  `stg_employer_contracts`, without the history model, at every contract start and end and at every order's
  purchase time, and compares it with the history model and with the tier stamped on `fct_orders`.
- **`test_int_employer_plan_tier_history_overlaps_and_ends`**, a unit test. It covers an overlap and a contract
  that ends with no successor. The data has no such contract, so an inclusive end changes no number on it,
  and only a unit test can catch that bug.
- **Relationships** for `stg_affiliate_transactions.member_id`, `fct_orders.member_id`, `fct_orders.employer_id`
  and `int_order_attribution.order_id`. All pass after both batches and after batch 1 alone, so they are `error`.
- **Reasons** next to the three warn-level tests that had none: `fct_clicks.member_id`,
  `stg_employers.country_code` and `mkt_conversion_by_tier_monthly.plan_tier`.
- `DESIGN.md` section 6 updated.

## How I tested it
- `make ci` on a fresh warehouse: lint clean. Batch 1 gave PASS=172, WARN=5, ERROR=0, and batch 2 gave
  PASS=176, WARN=1, ERROR=0. The warnings are the same expected ones as before.
- The mutation check again: all 23 deliberate bugs now fail at least one test. The rule 8 bug fails both
  `latest_row_wins` tests. The overlap bug fails the rule 6 singular and unit tests. The inclusive-end bug
  fails the unit test.
- `check-yaml` caught a duplicate `data_tests:` key in my first edit of `_core.yml`. YAML keeps only the
  last one, so that edit silently dropped the existing `expression_is_true` test on `fct_orders`. It is fixed
  in the commit, and that test runs again.

## What a reviewer should look at closely
- The `order_by` argument of `latest_row_wins` states the rule in the test. It must not be copied from the
  model's SQL, or the test would agree with a wrong model.
- The rule 6 singular test checks contract edges as well as order times, so it does not depend on an order
  happening to fall on a boundary.

## Left for later
- Replace `no_overlapping_intervals` with `dbt_utils.mutually_exclusive_ranges` if a reviewer prefers fewer
  custom tests. It is kept for now because its rows explain which two periods overlap.
- Add the mutation check to CI (TODO item 3 is the same idea for incremental models).
