# docs/design: DESIGN.md

## What changed and why
Adds `DESIGN.md` at the root, as the README's "What to build" step 7 asks. It is organised around the load
contract: batch 1 (2026-04-01) then batch 2 (2026-05-01, with late and re-sent data), each followed by
`dbt build` without `--full-refresh`, with `scripts/load_batch.py` unchanged. It covers layers and naming,
the grain of every model, the incremental strategy of `fct_clicks` and `fct_orders`, assumptions and data
issues, which tests warn after each batch and why, and what would change on Snowflake in production.

## How I tested it
Every number in it was re-checked on a fresh warehouse: `load-1`, `dbt seed`, `dbt run --empty`,
`dbt build` (PASS=160, WARN=5), then `load-2`, `dbt build` (PASS=164, WARN=1). `fct_clicks` and
`fct_orders` matched a `--full-refresh` build with 0 rows different. `load_batch.py` is identical to the
first commit.

## What a reviewer should look at closely
- Section 4, "What could still go wrong".
- Section 7, the Snowflake production notes, which are proposals, not built.

## Left for later
- `WORKFLOW.md`, SQLFluff with pre-commit, `make ci` and the CI workflow file.
