# feature/staging: sources and staging layer

## What changed and why

The first layer of the project: every raw feed gets a documented source with a freshness check and one
staging model that types, cleans and deduplicates it, with one stated grain. Nothing business-specific
(bot rule, attribution, plan tiers, FX gap filling) happens here; that belongs to the facts.

| Model | Grain | Main handling |
|---|---|---|
| `stg_employers` | one row per `employer_id` | newest version from the full extracts, `is_in_latest_extract` flag |
| `stg_employer_contracts` | one row per `contract_id` | newest version (later extracts fill in `effective_to`), dates typed, overlaps kept as delivered |
| `stg_members_cdc` | one row per change (`lsn`) | typed log, not collapsed, so deleted members keep their history; email dropped (PII, unused); later replaced by a hash, see `fix-staging-member-email-hash.md` |
| `stg_offers` | one row per `offer_id` | reads both document shapes; commission normalised to `commission_type` + `commission_rate` / `commission_flat_amount` |
| `stg_click_events` | one row per `event_id` | five timestamp formats parsed to UTC, redeliveries removed (first delivery wins), `actor_id` for the bot rule |
| `stg_affiliate_transactions` | one row per `transaction_id` | re-sent rows removed, `1,363.02` amounts parsed, currency upper-cased |
| `stg_fx_rates` | one row per (`rate_date`, `currency`) | typed; USD and weekend gaps are left to the facts |

Macros:
- `parse_event_timestamp`: epoch ms, ISO with `Z`, ISO with `±HH:MM` (or `±HHMM`), and zone-less text
  (UTC by rule 1), returned as a naive UTC `TIMESTAMP`. An unknown format becomes NULL so it shows up as a
  `not_null` failure instead of a broken run. It never depends on the session time zone; the profile also
  pins DuckDB's `TimeZone` to UTC.
- `parse_offer_commission`: the five ways the merchant API has sent commission (decimal, `"8%"`, flat
  object, `commission_rate`, `commission_flat_usd`).
- `keep_latest_version` / `is_in_latest_extract`: shared by the three full-extract feeds.
- `clean_text`, `clean_code`, `clean_enum`, `parse_amount`: trimming, casing and amount parsing.

### Decisions
- **Duplicate clicks: the first delivery wins.** 2,092 `event_id`s arrive more than once (663 across
  batches). Copies always agree on type, offer, actor and UTC instant; they differ only in IP, format and
  sub-second truncation. Keeping the earliest-loaded copy means a staged row never changes after it is
  first seen, which is what lets `fct_clicks` use `_loaded_at` as its incremental watermark.
- **Full extracts keep the newest version per key**, not only the keys in the newest load, so a removed
  employer/contract/offer would not silently drop history. No key has disappeared so far.
- **Staging is views.** The largest feed is about 100k rows; the incremental work happens in the facts.

## Data issues found (and where they are handled)

- `click_events`: five `occurred_at` formats; 2,092 redelivered event_ids (2,092 extra rows); 1,108 events
  for Jan-Mar arrive late in batch 2; 25 events have no `offer_id` (kept, can never be valid clicks); 6
  bot-like user agents (handled in `fct_clicks`).
- `offers`: schema change in batch 2 (`merchant` object flattened, `commission` split in two). Commission
  values are identical across batches after normalisation (checked for all 100 offers present in both).
- `affiliate_transactions`: 146 re-sent rows; two sale amounts with a thousands separator; currency in
  mixed case (`cad`, `usd`, ...); 12 batch 1 rows reference clicks that only arrive in batch 2 (the
  relationship test warns after batch 1 and passes after batch 2).
- `members_cdc`: emails with stray spaces, upper case and `+N` aliases (column dropped).
- `employer_contracts`: overlapping contracts (rule 6 resolves them downstream); 7 contracts get an
  `effective_to` in batch 2.
- `fx_rates`: no USD rows and no weekend/holiday rows.

## How it was tested

- `dbt build` on a fresh warehouse after `load-1`, then again after `load-2` without `--full-refresh`:
  65 passed, 1 warning (`stg_click_events.offer_id` not null, expected: 25 events have no offer).
  After batch 1 only there is a second expected warning: 12 transactions reference late clicks.
- Three unit tests: all timestamp formats land on the same UTC instant (including a date rollover and an
  unparseable value); first delivery wins and `delivery_count` is right; every commission shape normalises.
- Profiling queries against both batches (counts quoted above).
- `dbt docs generate` works.

## What a reviewer should look at closely

- `macros/parse_event_timestamp.sql`: the regexes decide which branch a value takes.
- The dedup ordering in `stg_click_events` and why first delivery (not most precise) wins.
- Freshness thresholds (warn 35 days, error 45 days, for monthly loads). On this static data
  `dbt source freshness` reports every source as stale today, so CI should not run it.

## Left for later

- Custom generic tests (for example "no overlapping validity ranges") belong with the history models.
- If staging ever outgrows views, `stg_click_events` is the first to make incremental.
- An `accepted_values` warning on country is the only check on employer data; a contract-level test on
  plan tier coverage belongs with the plan tier history.
