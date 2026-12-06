# docs/legacy-report-latent-problems: three more problems in the old revenue report

## What changed and why
The brief asks for every problem in the old report to be listed in the pull request. A line-by-line review
of the old SQL in the first commit (72fb798) against the 16 listed problems found three more. None of them
changes a number on this data, but each would give wrong or unstable numbers on other data:

17. Money summed as floating point (`double`).
18. The inner join to `raw.offers` silently drops orders on an offer missing from the feed.
19. `order by` inside a model is not kept for anyone who queries it.

They are added to `docs/pull_requests/feature-legacy-revenue-report.md` and, with evidence, to
`docs/legacy_report_audit.md`. No SQL changes.

## How I tested it
- Every line of the old SQL is now matched to at least one listed problem.
- Checked on both batches: every order's offer is in the offers feed and every status is lower case, so 17-19
  change no number today.
- For 18, checked that the replacement would not drop such an order silently: `fct_orders.offer_id` has an
  `error`-level `relationships` test to `stg_offers`, and the reconciliation test compares the report with
  `fct_orders`.

## What a reviewer should look at closely
- Problem 17 is only partly fixed by the replacement. Commission and revenue are still `double` in
  `fct_orders`, which is README TODO item 4.

## Left for later
- README TODO item 4 (decimal money end to end).
