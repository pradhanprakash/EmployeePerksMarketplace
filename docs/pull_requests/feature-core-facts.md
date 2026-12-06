# feature/core-facts: history models, fct_clicks and fct_orders

## What changed and why

The core layer that Finance and Marketing metrics are built on. Every business rule from rule 2 onwards
lives in exactly one model or macro here, so the marts only aggregate.

| Model | Grain | Rules |
|---|---|---|
| `int_member_employer_history` | member x period with one employer | 5 |
| `int_employer_plan_tier_history` | employer x period with one winning contract | 6 |
| `int_fx_rates_daily` | (date, currency), every day, USD included | 9 |
| `int_orders_latest_status` | order | 8 |
| `int_order_attribution` | order | 11 |
| `fct_clicks` (incremental) | click (`event_id`) | 2, 3, 4 |
| `fct_orders` | order | 7, 8, 9, 10, 11 |

Also:
- `plan_tier_employer_shares` seed (rule 7), so a share change is a one-line CSV change.
- Vars `bot_click_threshold` (10), `bot_user_agent_pattern` and `attribution_window_days` (7): change them
  with `--vars` or in `dbt_project.yml`, no SQL edits.
- Macros `is_bot_user_agent` / `is_bot_click_rate` (rule 3 in one place) and `is_valid_at` (the
  half-open `[valid_from, valid_to)` point-in-time join, used for both employer and plan tier).
- Custom generic tests `no_overlapping_intervals` and `contiguous_intervals`.

### Decisions
- **Deleted members keep their last employer.** A delete row opens a final period (`is_deleted`) with the
  employer the member had. One order (ORD-002568) is placed after its member was deleted and gets
  that employer's tier. (Asked Maya; this is the recommended reading of rule 5.)
- **Overlapping contracts:** the timeline is cut at every contract boundary and each slice takes the
  contract with the latest `effective_from` (tie: highest `contract_id`). Contract dates are UTC midnight.
- **Revenue columns are 0 unless approved.** `commission_usd`, `employer_share_usd` and `net_revenue_usd`
  sum straight into revenue; `order_commission_usd` keeps what a pending or reversed order would earn.
- **An order with `click_id` belongs to that click** even if the click hasn't reached the event feed yet
  (12 orders after batch 1; their clicks arrive in batch 2).
- **Attribution window:** `[purchased_at - 7 days, purchased_at]`, both ends inclusive, by timestamp (not
  calendar days); ties on `clicked_at` go to the higher `event_id`. No data falls on an edge or a tie.
- **`fct_orders` is a table, not incremental.** It depends on offers and contracts, which arrive as full
  extracts with no watermark, so an incremental version would recompute nearly everything for 2.8k rows.
  (Which model is the second incremental one is an open question with Maya.)

## Incremental strategy for fct_clicks
- **Key / strategy:** `event_id`, `delete+insert`.
- **Watermark:** `stg_click_events._loaded_at`. Staging keeps the first delivery of each event, so a staged
  row never changes and anything past the watermark is a click we haven't seen. An empty target (first
  run after `--empty`) loads everything.
- **Late data:** the click-rate rule depends on all of an actor's clicks in a UTC minute, so every
  (actor, minute) a new click touches is recomputed in full and replaced, old clicks included. The
  per-minute counts are always taken over all clicks, not only those in scope.
- **Offers arriving later:** clicks with `is_offer_known = false` are re-checked on every run.
- **Redeliveries** keep their first `_loaded_at` in staging, so they change nothing.
- **What could still go wrong:** a redelivery whose copy disagrees on actor or instant (never seen; staging
  documents that copies agree); a change to the bot vars needs `--full-refresh`; a load that lands
  rows with an older `_loaded_at` than the watermark.

## How I tested it
- Fresh warehouse: `load-1`, `dbt seed`, `dbt run --empty`, `dbt build`, then `load-2`, `dbt build`
  (no full refresh). Compared every row of `fct_clicks`, `fct_orders` and both history models with a
  `--full-refresh` build after both batches: **0 rows differ** in either direction.
- After batch 2: 140 nodes, PASS=139, WARN=1 (`not_null_stg_click_events_offer_id`, staging, expected).
  After batch 1: 5 expected warnings, all about clicks/members that only arrive in batch 2.
- Unit tests: the bot rule at 9 vs 10 clicks, user-agent matching, unknown offers and views
  (`test_fct_clicks_bot_rule`); a late click re-flagging 9 old clicks in an incremental run
  (`test_fct_clicks_late_click_reflags_old_minute`); the attribution window edges, invalid clicks,
  other offers and clicks after the purchase (`test_int_order_attribution_window`).
- Singular tests: `assert_net_revenue_follows_plan_tier_share`, `assert_attributed_clicks_match_order`.
- `dbt docs generate` succeeds.

Numbers after both batches: 67,579 clicks, 2,639 bot clicks (1,400 by user agent, 1,239 by click rate),
40 clicks on unknown or missing offers, 64,900 valid. 2,778 orders: 2,307 attributed by `click_id`, 386
by last valid click, 85 unattributed.

## What a reviewer should look at closely
- The `clicks_in_scope` / `actor_minutes` CTEs in `fct_clicks`: the counts must come from all clicks.
- `int_employer_plan_tier_history`'s slicing, and that `valid_to` stays NULL for open contracts.
- Severity choices: the click relationships on orders are `warn` on purpose (late clicks).

## Left for later
- **CI must create the incremental relation before unit tests:** dbt can't run a unit test with
  `is_incremental: true` until `fct_clicks` exists, so on a fresh warehouse run `dbt seed` and
  `dbt run --empty` before the first `dbt build`. `make ci` should do this.
- Plan tier at click time (needed for the conversion rate, rule 12) is not stored on `fct_clicks`,
  because a late CDC or contract change would make old rows stale; the marketing mart should join
  `fct_clicks` to the two history models with `is_valid_at`.
- Monitor the FX fill: `int_fx_rates_daily.is_filled` shows days using an older rate (132 so far,
  weekends).
