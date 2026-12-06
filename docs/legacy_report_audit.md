# Audit of the legacy offer revenue report

`models/legacy/offer_revenue_report.sql` is the report Finance uses every month. Finance says the numbers "look too
high" and "change when we re-run old months". Both complaints are correct. This note lists every problem found, with
evidence from the raw data, and the plan for the replacement.

Numbers below come from running the legacy SQL and ad hoc queries against `raw.*` after `make load-1` and after
`make load-1 && make load-2`.

## How wrong it is today

Monthly totals of the legacy report (sum over all offers):

| Month | Orders (batch 1) | Orders (batch 1+2) | Revenue (batch 1) | Revenue (batch 1+2) |
|---|---:|---:|---:|---:|
| 2026-01 | 3,849,950 | 10,376,284 | 1,528,007.12 | 2,052,316.85 |
| 2026-02 | 4,451,851 | 12,108,652 | 963,282.61 | 1,310,477.57 |
| 2026-03 | 3,653,418 | 14,933,130 | 875,637.66 | 1,826,691.53 |
| 2026-04 | | 8,982,454 | | 1,042,653.45 |

For comparison, the feed holds 608 distinct orders purchased in January 2026, of which 450 are `approved` on their
latest status row. The report overstates the order count by four orders of magnitude, and January moves by over 30%
between loads although January did not change that much.

## Problems found

### Wrong rows in

1. **Counts `pending` orders as revenue.** `where t.status in ('approved', 'pending')` ignores rule 8: only
   `approved` orders earn revenue.
2. **Uses every status row, not the latest.** The feed has one row per status change (5,059 rows for 2,778 orders).
   An order that went `pending` → `approved` is counted twice, and an order that was later `reversed` still counts
   through its earlier `approved` and `pending` rows (93 approved rows are followed by a reversal). Rule 8 says the
   status is the one on the row with the latest `reported_at`.
3. **Counts re-sent rows again.** Batch 2 re-sends rows already delivered in batch 1 (146 `transaction_id`s appear in
   both batches). The report has no deduplication, so every reload of old months adds to them. This is the main
   reason old months "change when we re-run them".

### Join fan-out

4. **Joins every click of the offer to every order of that offer.** `left join raw.click_events c on offer_id` has no
   member, click or time condition, so each order row is repeated once per click event on its offer, across all time.
   `count(*)`, `sum(sales)` and `sum(revenue)` are all multiplied by that. This is the cause of the order counts in the
   millions.
5. **Joins every version of the offer.** `raw.offers` is a full extract appended on every load (100 rows in batch 1,
   120 in batch 2, 220 in total). Offers present in both batches match twice, which doubles their orders, sales and
   revenue after batch 2.

### Wrong amounts

6. **No currency conversion.** `sale_amount` is in the order's `currency` (USD, CAD, GBP, EUR, also in lower case),
   but the report sums the raw amounts as if they were all USD. Rule 9 says to convert with the FX rate for the UTC
   date of `purchased_at`, or the most recent earlier rate.
7. **Decimal commission rates are divided by 100 again.** Offers give the rate either as `"8%"` or as `0.08`. The
   report strips `%` and divides by 100, which is right for `"8%"` but turns `0.08` into 0.08%.
8. **Flat commissions are dropped.** Some offers pay a flat USD amount per order
   (`{"type": "flat", "amount": 5, "currency": "USD"}`). `try_cast` of that JSON returns null, so those orders earn
   nothing. A flat commission is per order, not a share of the sale.
9. **The new offers schema is ignored.** In batch 2 the merchant API changed shape: `commission_rate` and
   `commission_flat_usd` replace `commission`, and `merchant_id`/`merchant_name` replace the nested `merchant` object.
   For those rows the report gets a null commission (so null revenue) and a null merchant. The commission values
   themselves did not change between batches, only the format.
10. **Thousands separators break the sale amount.** Two rows carry `"1,363.02"`, which `try_cast(... as double)`
    turns into null, so the sale silently disappears from `sales` and `revenue`.
11. **No employer share.** The report shows gross commission as "revenue". Net revenue (rule 10) subtracts the
    employer share (`basic` 0%, `plus` 10%, `premium` 20%) using the plan tier of the member's employer at
    `purchased_at`.

### Wrong clicks

12. **Clicks are not clicks.** `count(distinct event_id)` counts every event on the offer: `offer_view` events
    (28,565 of 97,627 rows) as well as `offer_click`, bot traffic (rule 3) and clicks on offers that don't exist
    (rule 4).
13. **Clicks are not scoped to the month.** The click join has no date condition, so every month row of an offer
    shows the offer's all-time click count.
14. **Clicks only show for offers with orders.** The report is driven by the transactions table, so an offer with
    clicks but no qualifying orders in a month is missing.

### Other

15. **Month from string slicing.** `substr(purchased_at, 1, 7)` works only while every timestamp is a
    `YYYY-MM-DD hh:mm:ss` string in UTC. It does today, but nothing checks it; the replacement uses a typed UTC
    timestamp from staging.
16. **Built straight on `raw.*`, with no tests.** None of the above could be caught, and the report reads raw tables
    directly instead of going through sources and staging.

### Latent (no number changes on this data)

These were found in a later line-by-line review. None of them changes a number on the two batches, but each would
give wrong or unstable numbers on other data.

17. **Money in floating point.** `try_cast(... as double)` sums sales and revenue as `double`, so totals can drift in
    the last digits and differ between runs. The replacement keeps sales in `decimal`. Commission and revenue are
    still `double` in `fct_orders`: README TODO item 4.
18. **Orders on an unknown offer disappear.** The inner `join raw.offers` drops any order whose offer is not in the
    offers feed, with no warning. Every order's offer is in the feed today. In the replacement, an unknown offer fails
    the `relationships` test on `fct_orders.offer_id`, and the reconciliation test, instead of vanishing.
19. **`order by` inside the model.** A model is a view or a table, and ordering inside it is not kept for anyone
    who queries it. It only costs a sort. The replacement has no `order by`; the reader sorts.

## Plan for the replacement

The replacement keeps the file name `models/legacy/offer_revenue_report.sql` so Finance's existing query keeps working,
and becomes a thin select over the tested marts:

- Orders, sales, commission and net revenue come from `fct_orders`: one row per order, latest status, deduplicated,
  sale amount in USD, commission parsed for all formats, employer share from the plan tier at `purchased_at`. Only
  `approved` orders are counted.
- Clicks come from `fct_clicks`: valid clicks only, counted in the month of the click.
- The two are aggregated separately to offer × month and then joined, so neither side can fan out the other.
- Merchant name comes from the deduplicated offers staging model, which reads both offer schemas.

It depends on the staging and fact models from the staging and facts branches, and is built after those merge.
