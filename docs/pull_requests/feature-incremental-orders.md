# feature/incremental-orders: incremental fct_orders

## What changed and why
Maya chose `fct_orders` as the second incremental model (besides `fct_clicks`). It is now
`incremental`, `delete+insert` on `order_id`.

An order depends on more than its own feed rows, so a plain watermark is not enough. An order is
reprocessed when any of these changed since the last run:

1. **Its feed rows:** `int_orders_latest_status._loaded_at` (newest feed row of the order) is after the
   watermark, which is `max(_loaded_at)` of the stored orders. This catches new orders, status changes
   and re-sent rows.
2. **Its attribution:** for an order without `click_id`, its member has a click loaded after the watermark.
   A new click can become the last valid click, or push an old minute over the bot threshold and
   invalidate the click the order was attributed to.
3. **Its lookups:** the FX rate, employer, plan tier, employer share and offer commission are looked up
   again for every order and compared with the stored values. Offers and contracts arrive as full extracts
   (every row is "new" on each load, so a watermark can't tell what changed), FX rates can be re-sent, and
   CDC rows can arrive late. These lookups are cheap point-in-time joins. The expensive parts, the
   attribution and the final row, only run for orders in scope.

To make that comparison possible, `fct_orders` now also stores `commission_rate`,
`commission_flat_amount` and `_loaded_at`. `int_orders_latest_status` and `int_order_attribution` became
views, so they are only evaluated for the orders being reprocessed.

## How I tested it
- Fresh warehouse: `load-1`, `dbt seed`, `dbt run --empty`, `dbt build`, then `load-2`, `dbt build`.
  Compared with a `--full-refresh` build after both batches: **0 rows differ** in `fct_orders`,
  `fct_clicks` or either history model.
- The batch 2 run reprocessed 1,493 of 2,778 orders. Running again with no new data reprocesses 0.
- New unit test `test_fct_orders_incremental_scope`: an unchanged order is not re-emitted, while an
  order with a stale plan tier, one with a new feed row, and one whose member has a new click all are.
  I checked that the test fails if the watermark filter is removed.
- Full `dbt build` after batch 2: PASS=164, WARN=1 (the expected staging warning on clicks without an
  offer).

## What a reviewer should look at closely
- The third branch of `orders_to_process`: every lookup the row depends on must be in the comparison.
  If a new input is added to `fct_orders` later, it has to be added there too, or it needs a
  `--full-refresh`.
- `-- depends_on: stg_click_events`: the ref only exists inside the incremental branch.

## Left for later
- Changing `attribution_window_days` or the bot vars still needs a `--full-refresh` of both facts.
- Step 2 is a superset: any new click by the member reprocesses all of their orders without `click_id`.
  Narrowing it to the same offer and window would save work at scale.
