# Answers

Numbers after `make load-1 && dbt build` followed by `make load-2 && dbt build` (no `--full-refresh`). Each
answer has its query in `analyses/`; run `dbt compile` and execute the compiled SQL in
`target/compiled/perkline/analyses/`. All times are UTC.

## Q1. Net revenue per month, January to April 2026

`analyses/q1_net_revenue_by_month.sql`, from `fin_revenue_monthly`.

| Month | Approved orders | Gross commission (USD) | Employer share (USD) | Net revenue (USD) |
|---|---:|---:|---:|---:|
| 2026-01 | 450 | 3,224.48 | 365.40 | 2,859.08 |
| 2026-02 | 471 | 3,088.15 | 298.83 | 2,789.32 |
| 2026-03 | 597 | 4,076.70 | 404.79 | 3,671.91 |
| 2026-04 | 208 | 1,340.95 | 136.60 | 1,204.35 |

Only orders whose latest status is `approved` count (rule 8). Revenue belongs to the month of
`purchased_at` (rule 10). April is low because most April orders are still `pending` at the 2026-05-01 load;
it will grow as they are approved, so April should be read as provisional.

## Q2. Top 5 offers by valid clicks, March 2026

`analyses/q2_top_offers_valid_clicks_march.sql`, from `mkt_offer_clicks_daily`.

| Offer | Merchant | Valid clicks |
|---|---|---:|
| OF0004 | Merchant 051 | 3,278 |
| OF0090 | Merchant 058 | 1,756 |
| OF0054 | Merchant 055 | 1,269 |
| OF0023 | Merchant 052 | 775 |
| OF0007 | Merchant 068 | 578 |

Valid clicks: deduplicated `offer_click` events, not bots, on an offer that exists (rules 2 to 4).

## Q3. Conversion rate by plan tier, clicks in January to March 2026

`analyses/q3_conversion_rate_by_tier.sql`, from `mkt_conversion_by_tier_monthly`.

| Plan tier | Valid member clicks | Attributed orders, not reversed | Conversion rate |
|---|---:|---:|---:|
| basic | 17,309 | 450 | 2.60% |
| plus | 17,883 | 702 | 3.93% |
| premium | 9,358 | 579 | 6.19% |

The tier is the plan tier of the member's employer at the time of the click (rules 5, 6 and 12). Orders are
counted against the click they are attributed to, whatever month the order falls in. Every non-reversed
attributed order points to a valid member click, so no order is lost from the numerator.

## Q4. Unattributed orders, duplicate and bot clicks

`analyses/q4_unattributed_orders_and_removed_clicks.sql`.

- **85 orders could not be attributed** to a click (79 of them are not reversed, 50 are approved). The other
  2,693 orders are attributed: 2,307 through `click_id`, 386 through the member's last valid click on the
  same offer in the 7 days before purchase.
- **1,483 duplicate click rows removed**: extra deliveries of an `offer_click` `event_id` already seen
  (69,062 click rows in, 67,579 distinct clicks out).
- **2,639 bot clicks removed** out of the 67,579 distinct clicks: 1,400 by user agent and 1,239 by the
  10-clicks-a-minute rule (no click matched both).
- Not asked, but also excluded from valid clicks: 40 non-bot clicks whose offer is unknown (25 of them carry
  no `offer_id` at all). That leaves 64,900 valid clicks.
