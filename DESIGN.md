# DESIGN

How the Perkline dbt project turns the raw feeds into models Finance and Marketing can rely on, and why it
gives the same, correct results whether the data arrives in one load or in two.

## 1. The contract: two batches, no full refresh

Data arrives in two batches, the way it would in production:

| Batch | Loaded at (`_loaded_at`) | Contains |
|---|---|---|
| 1 | 2026-04-01 06:00 | Everything known by end of March 2026 |
| 2 | 2026-05-01 06:00 | Everything new in April, **including late and re-sent data about earlier months** |

The project must give correct results after `make load-1 && dbt build`, and again after
`make load-2 && dbt build` **without** `--full-refresh`. `scripts/load_batch.py` stands in for the production
loaders and is not changed (it is identical to the first commit).

Everything below follows from that contract:

- **Raw is append-only.** Each load adds rows to `raw.*` with its `_batch_id` and `_loaded_at`; nothing is
  updated or deleted. Every model must therefore cope with the same fact arriving twice, arriving late, or
  being corrected by a later row.
- **Correct after batch 1** means the models reflect everything known on 2026-04-01, with tests that only
  fail on things batch 1 cannot know yet set to `warn` (section 6).
- **Correct after batch 2** means the incremental models hold exactly what a `--full-refresh` would build.
  This was checked row by row: after `load-1`, `dbt build`, `load-2`, `dbt build`, `fct_clicks` (67,579 rows)
  and `fct_orders` (2,778 rows) have **0 rows different** in either direction from a full refresh.

What each batch brings, per raw table:

| Raw table | Load type | Batch 1 rows | Batch 2 rows | What batch 2 does to earlier data |
|---|---|---|---|---|
| `employers` | full extract | 40 | 40 | Repeats every employer |
| `employer_contracts` | full extract | 61 | 68 | New contracts; 7 old ones get an `effective_to` |
| `members_cdc` | change log | 5,206 | 403 | New changes, ordered by `_lsn` |
| `offers` | full extract (JSON) | 100 | 120 | New offers; **schema change** (commission split, merchant flattened), same values |
| `click_events` | at-least-once (JSON) | 68,970 | 28,657 | 1,108 late Jan-Mar clicks; 663 event_ids re-sent across batches |
| `affiliate_transactions` | one row per status change | 3,387 | 1,672 | Status changes to old orders; 146 exact re-sent rows |
| `fx_rates` | daily rates | 258 | 63 | April rates |

## 2. Layers and naming

| Layer | Schema | Prefix | Materialisation | Job |
|---|---|---|---|---|
| Sources | `raw` | - | loaded by `load_batch.py` | Descriptions and freshness checks only |
| Staging | `main_staging` | `stg_` | view | Type, clean, deduplicate; one grain per model; no business rules |
| Seeds | `main_reference` | - | seed | `plan_tier_employer_shares` (rule 7) |
| Intermediate | `main_intermediate` | `int_` | table (views where only the facts read them) | Histories and reusable building blocks |
| Core marts | `main_core` | `fct_` | **incremental** | One row per click and per order, every business rule applied |
| Finance / Marketing marts | `main_finance`, `main_marketing` | `fin_`, `mkt_` | table | Aggregates only, no new rules |
| Legacy | `main_legacy` | - | table | `offer_revenue_report`, rebuilt on the marts |

Each business rule lives in exactly one model or macro. The marts only aggregate, so a rule change is made in
one place. Macros: `parse_event_timestamp`, `parse_offer_commission`, `keep_latest_version` /
`is_in_latest_extract`, the bot rule (`is_bot_user_agent`, `is_bot_click_rate`), the point-in-time join
`is_valid_at`, and small cleaning helpers (`clean_text`, `clean_code`, `clean_enum`, `parse_amount`).

The rules that will change are vars in `dbt_project.yml`, not SQL: `bot_click_threshold` (10),
`bot_user_agent_pattern` and `attribution_window_days` (7).

## 3. Grain of each model

| Model | Grain | How it stays correct across batches |
|---|---|---|
| `stg_click_events` | one row per `event_id` | First delivery wins, so a staged row never changes once seen |
| `stg_affiliate_transactions` | one row per `transaction_id` | Re-sent rows removed |
| `stg_members_cdc` | one row per change (`lsn`) | The log is kept whole; deleted members keep history; email kept only as `email_hash` |
| `stg_offers` | one row per `offer_id` | Newest version across extracts; both JSON shapes read |
| `stg_employers` | one row per `employer_id` | Newest version across extracts |
| `stg_employer_contracts` | one row per `contract_id` | Newest version, so later `effective_to` values win |
| `stg_fx_rates` | one row per (`rate_date`, `currency`) | Typed only |
| `int_member_employer_history` | member x period with one employer | Rebuilt from the full log every run |
| `int_employer_plan_tier_history` | employer x period with one winning contract | Rebuilt from the latest contracts every run |
| `int_fx_rates_daily` | (date, currency) for every day, USD included | Gaps filled with the most recent earlier rate |
| `int_orders_latest_status` | one row per order | Status from the latest `reported_at` |
| `int_order_attribution` | one row per order | Rule 11 |
| `fct_clicks` | one row per click (`event_id`) | Incremental, section 4 |
| `fct_orders` | one row per order | Incremental, section 4 |
| `fin_revenue_monthly` | one row per purchase month | Table, rebuilt from `fct_orders` |
| `fin_offer_revenue_monthly` | (`offer_id`, `purchased_month`) with orders | Table |
| `mkt_offer_clicks_daily` | (`offer_id`, `click_date`) with clicks | Table |
| `mkt_conversion_by_tier_monthly` | (`click_month`, `plan_tier`) | Table; plan tier at click time joined from the histories |
| `offer_revenue_report` | offer x UTC month with orders | Table |

Staging stays as views: the largest feed is about 100k rows, and making the staging layer stateful would add a
second place where late data has to be handled. The histories and marts are cheap enough to rebuild on every
run, which makes them correct for late CDC rows and contract changes by construction.

## 4. Incremental strategy

Both facts use `delete+insert` on their key. A batch can change old rows, so both models work out which rows
a load touched, rebuild those rows completely, and replace them.

### `fct_clicks`

- **Key:** `event_id`.
- **Watermark:** `stg_click_events._loaded_at`, compared with `max(_loaded_at)` already in the table. Because
  staging keeps the first delivery of each event, anything past the watermark is a click never seen before.
- **Late data:** the click-rate bot rule depends on every click an actor made in a UTC minute. A late click can
  push an old minute to 10 clicks and turn 9 clicks already stored into bot clicks. So every
  (actor, minute) touched by a new click is recomputed in full, old clicks included, and the per-minute counts
  are always taken over all clicks, not only new ones.
- **Redeliveries:** a re-sent event keeps its first `_loaded_at` in staging, so it is never past the watermark
  and changes nothing.
- **Offers arriving later:** clicks with `is_offer_known = false` are re-checked on every run, so a click
  becomes valid when its offer appears in a later extract.

### `fct_orders`

- **Key:** `order_id`.
- **Why not a plain watermark:** an order depends on its feed rows, on clicks, and on lookups (FX, employer,
  plan tier, employer share, offer commission) that arrive as full extracts or late CDC rows. An order is
  reprocessed when any of these changed since the last run:
  1. **Its feed rows:** its newest feed row is past the watermark (`max(_loaded_at)` of stored orders). This
     covers new orders, status changes and re-sent rows.
  2. **Its attribution:** for an order without `click_id`, its member has a click loaded past the watermark.
     A new click can become the last valid click, or invalidate the click the order had through the bot rule.
  3. **Its lookups:** FX rate, employer, plan tier, share and commission are looked up again for every order
     and compared with the stored values. These are cheap point-in-time joins; the expensive attribution and
     the final row only run for orders in scope.
- In batch 2, 1,493 of 2,778 orders were reprocessed. A run with no new data reprocesses 0.

### What could still go wrong

- A load that lands rows with a `_loaded_at` older than the watermark would be skipped. The loader always
  stamps the load time, but a backfill tool might not.
- A redelivered click whose copy disagrees on actor or instant (never seen: copies differ only in IP and
  timestamp format).
- Changing `bot_click_threshold`, `bot_user_agent_pattern` or `attribution_window_days` needs a
  `--full-refresh` of both facts, because stored rows were computed with the old values.
- A new input added to `fct_orders` must also be added to the lookup comparison, or it needs a full refresh.
- Unit tests on an incremental model read the columns of `this` from the warehouse unless the fixture
  gives them. On a fresh warehouse the relation does not exist yet, so the `this` fixtures in
  `_core__unit_tests.yml` use `format: sql` with explicit types. A new incremental unit test must do the
  same, or the first `dbt build` after `make load-1` fails.

## 5. Assumptions and data issues

Where the data and a business rule disagree, the rule wins and the choice is written down here.

**Assumptions**
- Repeated clicks: the first delivery wins (confirmed with Maya). Copies always agree on type, offer, actor and
  UTC instant.
- Deleted members keep their last employer; one order (ORD-002568), placed after its member's delete row,
  takes that employer's tier (rule 5 as written, confirmed with Maya).
- Overlapping contracts: the timeline is cut at every boundary and each slice takes the contract with the
  latest `effective_from` (tie: highest `contract_id`). Contract dates are UTC midnight.
- An order with a `click_id` belongs to that click even if the click has not reached the event feed yet
  (12 orders after batch 1; their clicks arrive in batch 2).
- Attribution window: `[purchased_at - 7 days, purchased_at]`, both ends inclusive, by timestamp; ties on
  `clicked_at` go to the higher `event_id`.
- Revenue columns are 0 unless the order is approved; `order_commission_usd` keeps what a pending or reversed
  order would earn.
- Member email is not needed for any metric; only `md5(lower(trim(email)))` is kept (confirmed with Maya).

**Data issues found**
- `click_events`: five `occurred_at` formats (epoch ms, ISO `Z`, ISO with offset, zone-less text), all parsed
  to UTC; 2,092 redelivered event_ids; 1,108 late Jan-Mar clicks in batch 2; 25 events with no `offer_id`;
  bot user agents and actors at exactly 9 clicks in a minute (threshold edge).
- `offers`: schema change in batch 2; commission values unchanged after normalising all five shapes.
- `affiliate_transactions`: 146 re-sent rows; two sale amounts with a thousands separator (`1,363.02`);
  currency codes in mixed case.
- `members_cdc`: emails with stray spaces, upper case and `+N` aliases.
- `employer_contracts`: overlapping contracts; 7 contracts closed in batch 2.
- `fx_rates`: no USD rows and no weekend or holiday rows (filled from the most recent earlier rate).
- Source freshness: the data stops at 2026-05-01, so `dbt source freshness` reports every source as stale
  today. The thresholds (warn 35 days, error 45) fit monthly loads; the check is left out of `make ci`.

## 6. Tests and what they say about each batch

`error` is used where a failure means a number is wrong; `warn` where batch 1 cannot know the answer yet, or
where the data is known to be dirty and is handled downstream.

| Test | After batch 1 | After batch 2 | Why |
|---|---|---|---|
| `not_null` on `stg_click_events.offer_id` | warn (19) | warn (25) | Events without an offer are kept; they can never be valid clicks |
| Orders' `click_id` relationships to clicks (3 tests) | warn (12) | pass | 12 batch 1 orders point at clicks that arrive in batch 2 |
| `fct_clicks.member_id` relationship to members | warn (1) | pass | A member's CDC insert arrives in batch 2 |

Result of the full run on a fresh warehouse: batch 1 PASS=172, WARN=5, ERROR=0; batch 2 PASS=176, WARN=1,
ERROR=0.

- **Custom generic tests.** `contiguous_intervals` (no gaps or overlaps, and exactly one open-ended row per
  member) and `no_overlapping_intervals` guard the histories. `latest_row_wins` checks that a one-row-per-key
  model takes the newest row of its source (rule 8): a wrong sort direction would pass every other test.
- **Singular tests.** Six check business rules: plan tier from contracts (rule 6), net revenue and employer
  share (rules 7, 8, 10), FX and commission (rule 9), attribution (rule 11), conversion rate (rule 12) and the
  revenue report reconciling to the orders. Two warn-level ones flag stale FX rates and orders that drop out
  of the conversion rate.
- **Unit tests** cover timestamp parsing, first delivery of a click, every commission format, the bot rule at
  9 and 10 clicks, a late click re-flagging an old minute, the attribution window edges, overlapping contracts
  and a contract that ends with no successor, and the incremental scope of `fct_orders`.
- **Mutation check.** 23 deliberate bugs, one at a time (wrong sort, inclusive instead of exclusive end,
  missing `/ 100`, pending orders earning, and so on). Every one makes at least one test fail.

## 7. Running this on Snowflake in production

- **Loading:** the real loaders (Fivetran, Snowpipe or similar) take the place of `load_batch.py`, landing
  append-only raw tables with a load timestamp. The watermark logic is unchanged, but it should compare with a
  small lookback (for example `_loaded_at > max - 1 hour`) to survive loads that commit out of order.
- **Orchestration:** run `dbt build` after each load finishes (Airflow, Dagster or dbt Cloud jobs triggered by
  the loader), not on a fixed clock. Run `dbt source freshness` on a schedule and alert on it.
- **Environments:** separate `dev` (per-developer schemas), `ci` and `prod` databases; zero-copy clones of prod
  give CI and dev realistic data cheaply.
- **CI/CD:** on every pull request, lint with SQLFluff and run `dbt build --select state:modified+` with
  `--defer` against the prod manifest. Merges to `main` deploy to prod. A periodic full-refresh comparison
  (as done here) catches drift in the incremental models.
- **Incremental on Snowflake:** `merge` on the same keys, `fct_clicks` clustered by `clicked_date`. A
  `--full-refresh` is needed when the bot or attribution vars change; schedule it rather than run it ad hoc.
- **Monitoring:** test results and warning counts over time, row counts per load, the share of filled FX days
  (`int_fx_rates_daily.is_filled`), unattributed orders and bot click share, with alerts when they jump.
- **Cost:** a small warehouse with auto-suspend for the hourly or daily builds; only the incremental facts
  touch large data. Use query tags per model to see where credits go, and keep staging as views unless a
  feed grows enough to need its own incremental model (`stg_click_events` first).
