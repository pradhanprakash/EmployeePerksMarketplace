# feature/legacy-revenue-report: Finance and Marketing marts, the answers, and the fixed revenue report

## What changed and why

Finance does not trust `models/legacy/offer_revenue_report.sql` and Marketing wants reliable click numbers.
This branch adds the marts both teams read from, answers Q1 to Q4, and replaces the legacy report with a
version built on the tested core models.

| Model | Schema | Grain | Used for |
|---|---|---|---|
| `fin_revenue_monthly` | finance | one row per purchase month | Q1 |
| `fin_offer_revenue_monthly` | finance | one row per (offer, purchase month) with orders | the revenue report |
| `mkt_offer_clicks_daily` | marketing | one row per (offer, click date) | Q2, the revenue report |
| `mkt_conversion_by_tier_monthly` | marketing | one row per (click month, plan tier) | Q3 |
| `offer_revenue_report` | legacy | one row per (offer, month) with orders or valid clicks | Finance's monthly report |

Also: `analyses/q1` to `q4`, `ANSWERS.md`, and `docs/legacy_report_audit.md`.

### Problems found in the old report

Full evidence is in `docs/legacy_report_audit.md`. In short:

1. Counted `pending` orders as revenue (only `approved` earns, rule 8).
2. Used every status-change row instead of each order's latest status, so orders counted once per status
   change, and reversed orders still counted.
3. No deduplication: 146 rows re-sent in batch 2 are counted again, so old months grow on every reload.
4. Joined every click on an offer to every order on that offer: orders, sales and revenue were multiplied
   by the offer's all-time click count (10.4M "orders" in January against 608 real ones).
5. Joined every version of the offer from the appended full extracts, doubling offers present in both
   batches.
6. No FX conversion: CAD, GBP and EUR amounts summed as USD (and lower-case currency codes ignored).
7. Decimal commission rates (`0.08`) divided by 100 again, giving 0.08%.
8. Flat per-order commissions (`{"type": "flat", ...}`) turned into NULL and dropped.
9. Batch 2's new offers schema (`commission_rate`, `commission_flat_usd`, flat `merchant_*`) not read:
   NULL revenue and NULL merchant for those rows.
10. Sale amounts with thousands separators (`1,363.02`) silently became NULL.
11. No employer share: gross commission reported as revenue (rule 10).
12. "Clicks" counted views, bot clicks and clicks on unknown offers.
13. Clicks not scoped to the month: every month showed the offer's all-time clicks.
14. Offers with clicks but no orders in a month were missing.
15. Month taken by slicing the timestamp string instead of from a typed UTC timestamp.
16. Read `raw.*` directly with no tests.

Found in a later review (no number changes on this data):

17. Money summed as floating point (`double`). Sales are `decimal` in the replacement; commission and revenue
    are still `double` (README TODO item 4).
18. The inner join to `raw.offers` silently dropped orders on an offer missing from the feed. Now a
    `relationships` test and the reconciliation test fail instead.
19. `order by` inside a model is not kept for anyone who queries it.

### The new report

Same grain and the same first columns as before (`offer`, `merchant`, `month`, `orders`, `sales`, `revenue`,
`clicks`), so Finance's existing use keeps working, plus `gross_commission` and `employer_share` beside
`revenue` so the drop from the old numbers can be explained. Orders and clicks are aggregated to
offer × month separately and then joined, so neither can fan out the other.

### Decisions

- **Marts round late.** `fin_offer_revenue_monthly` keeps unrounded amounts so offers add up exactly to the
  monthly totals; `fin_revenue_monthly` and the report round to cents at the end.
- **Plan tier for conversion is looked up in the mart**, from the member and plan-tier history models with
  `is_valid_at`, not stored on `fct_clicks`: late CDC or contract changes would leave stale tiers on
  incremental click rows.
- **Conversion numerator only counts orders whose attributed click is a valid member click**, so the rate
  compares like with like. On this data that excludes nothing.
- **Marts are tables**, rebuilt on every run: they are small aggregates over the incremental facts, so a
  full rebuild is cheap and always consistent with the facts.

## How it was tested

- Fresh warehouse: `load-1`, `dbt seed`, `dbt run --empty`, `dbt build`; then `load-2`, `dbt build`
  without `--full-refresh`: PASS=144, WARN=1 (the known `stg_click_events.offer_id` not-null warning),
  ERROR=0. The marts' tests are part of that run.
- New tests: uniqueness of each mart's grain, `relationships` from the offer mart to `stg_offers`,
  `net = gross - share` per month, click counts consistent (`valid + bot <= clicks`), and a singular test
  `assert_revenue_report_reconciles_to_orders` that checks the report and `fin_revenue_monthly` add up to
  the approved orders in `fct_orders` every month.
- Q1 net revenue matches the figures the core-facts branch reported independently.
- The old report was run against both batches to measure how wrong it was (table in the audit).

## What a reviewer should look at

- `mkt_conversion_by_tier_monthly`: the point-in-time joins and the numerator restriction.
- The report's `inner join` to `stg_offers`: it drops rows for offer ids that don't exist. None do today
  (every order's offer exists, and clicks on unknown offers are never valid).
- April in Q1 is provisional: most April orders are still `pending` at the last load.

## Left for later

- A Finance-facing note on the changed definitions before the new report replaces the old one in their
  monthly pack, since every historical number goes down.
- Exposures for the Finance report and the Marketing dashboard, so lineage shows who reads what.
- If Finance needs month-end numbers frozen, a snapshot of `fin_revenue_monthly` at each close.
