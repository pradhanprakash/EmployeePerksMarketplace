# feature/ci-tooling: SQLFluff, pre-commit, make ci and the CI workflow

## What changed and why
The README's engineering practices ask for SQL linting with committed config, pre-commit hooks, a `make ci`
target and a CI workflow file. This branch adds all four.

- **`.sqlfluff` / `.sqlfluffignore`:** DuckDB dialect with the dbt templater, lowercase everywhere, trailing
  commas, explicit aliases, 120 columns. Three rules are off on purpose: ST06 (reorders select lists),
  AM04 (flags every `select *` from a CTE, the house style) and RF04 (would rename output columns such as
  `month` that Finance already reads). `template_blocks_indent = false` keeps the CTEs inside
  `{% if is_incremental() %}` at CTE level.
- **Lint fixes:** layout only. One select target per line, `qualify` on one line, join conditions with the
  earlier table first, aliases in the correlated subqueries of the two facts and in the Q4 analysis.
- **`.pre-commit-config.yaml`:** whitespace, end of file, YAML, merge conflicts, large files, and
  `sqlfluff-lint` on models, tests and analyses (`sqlfluff-fix` is a manual-stage hook).
- **`requirements.txt`:** adds `sqlfluff`, `sqlfluff-templater-dbt` and `pre-commit`.
- **`Makefile`:** `make lint`, and `make ci`, which lints, then loads batch 1 and batch 2 into a fresh
  warehouse at `target/ci/warehouse.duckdb` (via `WAREHOUSE_PATH`, so the dev `warehouse.duckdb` is never
  touched) and runs `dbt build` after each, without `--full-refresh`. Before the first build it runs
  `dbt seed` and `dbt run --empty`, because the incremental unit tests need the relations to exist.
  `make setup` now also runs `pre-commit install`.
- **`.github/workflows/ci.yml`:** on pull requests and pushes to main: install, `pre-commit run --all-files`,
  `make ci`, `dbt docs generate`, and keep `run_results.json` and the manifest as artefacts.

`dbt source freshness` is not part of CI: the data stops on 2026-05-01, so it reports every source as stale.

## How I tested it
- `make ci` passes: lint clean; batch 1 `dbt build` PASS=160, WARN=5, ERROR=0; batch 2 PASS=164, WARN=1,
  ERROR=0. The dev warehouse was untouched.
- The lint fixes change no results: `fct_clicks`, `fct_orders`, every Marketing mart, `fin_revenue_monthly`,
  the legacy report and the plan tier history are identical row for row to a build from before the
  branch. `fin_offer_revenue_monthly` differs only in the 13th decimal place (unrounded float sums; that
  model was not touched).
- `pre-commit run --all-files` passes, and `dbt docs generate` works on the CI warehouse.

## What a reviewer should look at closely
- The three excluded rules in `.sqlfluff`.
- `make ci` writing to `target/ci`, so it can run next to a dev session.

## Left for later
- An automated check in CI that the incremental facts match a `--full-refresh` after batch 2 (done by hand
  so far, 0 rows different).
- `fin_offer_revenue_monthly` keeps unrounded float sums, so a rebuild can differ in the 13th decimal;
  `decimal` amounts would make it exact.
