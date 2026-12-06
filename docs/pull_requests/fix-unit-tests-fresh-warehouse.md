# fix/unit-tests-fresh-warehouse: the first `dbt build` works on a fresh warehouse

## What changed and why
The README's first run is `make load-1` followed by `dbt build`, and the brief requires correct results after
exactly that. On a fresh warehouse it failed: the incremental unit tests on `fct_clicks` and `fct_orders` give
a fixture for `this`, and dbt reads the columns of the real relation to build that fixture. Before the first
build the relation does not exist, so the unit test errored and 61 downstream models and tests were skipped.
`make ci` only passed because it ran `dbt seed` and `dbt run --empty` first.

- The two `this` fixtures in `models/marts/core/_core__unit_tests.yml` now use `format: sql` with explicit
  types (only the columns the incremental logic reads), so dbt does not need the relation.
- `make ci` drops the `dbt seed` and `dbt run --empty` steps and runs the same first build as the README.
- `DESIGN.md` ("What could still go wrong") explains the rule for future incremental unit tests.

## How I tested it
- Fresh warehouse: `make load-1 && dbt build` passes (160 pass, 5 warn, 0 errors), then
  `make load-2 && dbt build` passes (164 pass, 1 warn).
- `make ci` passes from scratch, and `pre-commit run --all-files` passes.
- After batch 2, `fct_clicks` and `fct_orders` match a `--full-refresh` rebuild row for row (0 differences in
  either direction).
- Broke one expected row of the late-click unit test on purpose: the test failed, so the new fixtures still
  feed the incremental branch.

## What a reviewer should look at closely
- The fixture types match the stored columns (`decimal(18, 8)` for `usd_per_unit`, `decimal(5, 4)` for
  `employer_share_pct`, `double` for `commission_rate`), so the `is distinct from` comparisons in `fct_orders`
  behave as they do on the real table.

## Left for later
- Nothing for this change. Older pull request notes still mention the `dbt run --empty` step: they describe
  how those branches were tested at the time and are left as written.
