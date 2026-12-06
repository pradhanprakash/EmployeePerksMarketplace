# docs/todo-beyond-brief: what the project needs beyond the brief

## What changed and why
Maya asked for an independent review of the final bundle: open it fresh, read the README, check for missing
features, re-test everything, and list what the project should have even though the brief does not ask for
it. This branch adds that list to `README.md` as a new section, `TODO: Beyond the brief`, placed after the
security TODO and before the governance principles. No code changes.

Review result: every requirement in the brief is met. Nothing is missing.

## How I tested it
All from a fresh clone of `perkspot-all.bundle` in an empty directory:
- `git bundle verify`: complete history, 13 branches plus `main`. Every branch is merged into `main` with
  `--no-ff`, and each branch has a note in `docs/pull_requests/`.
- `make setup PYTHON=python3.12`: `pip install` worked. `dbt deps` failed because `hub.getdbt.com` was
  blocked in the review sandbox, so `dbt_utils` 1.4.2 was installed into `dbt_packages/` by hand. This is
  TODO item 6.
- README first run, fresh warehouse: `make load-1 && dbt build` gave PASS=160 WARN=5 ERROR=0, and
  `make load-2 && dbt build` gave PASS=164 WARN=1 ERROR=0. Both match `DESIGN.md` section 6.
- `dbt build --full-refresh` after batch 2, then every table diffed against the incremental run.
  `fct_clicks` and `fct_orders` match exactly. Only `fin_offer_revenue_monthly` differs: 65 rows, by about
  1e-13 USD of float summation noise. This is TODO item 4.
- `make ci` passed. `pre-commit run --all-files` passed. `dbt docs generate` passed.
- The analyses reproduce every number in `ANSWERS.md`.
- Q1 to Q4 were recomputed from `raw.*` with separate SQL written from the business rules alone, without the
  project's models. Every number matches, including the attribution split (2,307 by `click_id`, 386 by
  window, 85 unattributed), duplicates (1,483), and bots (1,400 by user agent, 1,239 by click rate). Also
  checked: no order points to a bot click, or to a click on another offer, by another member, or after the
  purchase.
- `--vars` for the bot threshold and the attribution window reach the compiled SQL.
- `dbt source freshness` reports every source `ERROR STALE`, as `DESIGN.md` expects for this static data.

## What a reviewer should look at closely
- Items 1 and 2 (month-end close and reconciliation with the network): they decide whether Finance will trust
  the numbers, not only whether they are correct.

## Left for later
- All 11 TODOs.
- Not changed, and noted only: the first commit's message differs from the one the README suggests. The
  first commit is kept as it is. The brief also names the bundle `perkline-<your-name>.bundle`.
