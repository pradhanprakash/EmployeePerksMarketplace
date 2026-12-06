# WORKFLOW

How this project was built: branches, order, testing, and how it would run in a team.

## Branching and commits

- The first commit is the assessment as received and is never changed, so every change can be diffed
  against it.
- Each piece of work is a branch named for what it delivers (`feature/…`, `fix/…`, `docs/…`, `test/…`), merged into
  `main` with `git merge --no-ff` as if it were a pull request, and kept afterwards. Each branch has the
  pull request it would have opened in `docs/pull_requests/<branch>.md`: what changed and why, how it was
  tested, what a reviewer should look at, and what is left for later.
- Commits are small and use conventional prefixes (`feat`, `fix`, `test`, `docs`, `style`, `chore`,
  `build`, `ci`) with the layer in brackets, for example `feat(core): …`. Tests land in their own commit
  next to the code they cover.
- Nothing generated is committed: `warehouse.duckdb`, `target/`, `dbt_packages/`, `.venv/` and logs are in
  `.gitignore`, and a pre-commit hook blocks large files.

| Order | Branch | What it delivered |
|---|---|---|
| 1 | `feature/staging` | Sources with freshness, one staging model per raw table, timestamp and commission macros, staging tests |
| 2 | `feature/core-facts` | Employer and plan tier histories, daily FX, incremental `fct_clicks`, `fct_orders`, custom generic tests |
| 3 | `feature/legacy-revenue-report` | Finance and Marketing marts, `ANSWERS.md` with `analyses/`, the rebuilt legacy report and its problem list |
| 4 | `fix/staging-member-email-hash` | Keep a hash of member email instead of dropping the column |
| 5 | `feature/incremental-orders` | `fct_orders` made incremental, with a unit test of what it reprocesses |
| 6 | `docs/design` | `DESIGN.md` |
| 7 | `feature/ci-tooling` | SQLFluff, pre-commit, `make ci`, the CI workflow file |
| 8 | `docs/workflow` | This file |
| 9 | `docs/security-todo` | Security review findings as a TODO section in `README.md` |
| 10 | `fix/unit-tests-fresh-warehouse` | Typed `this` fixtures so the first `dbt build` passes on a fresh warehouse; `make ci` no longer needs a workaround |
| 11 | `docs/submission-note` | Note in `README.md` on the GitHub repository used during development |
| 12 | `docs/security-and-governance` | Security review re-checked on the final `main`; future governance principles |
| 13 | `docs/todo-beyond-brief` | Independent review of the bundle; what the project needs beyond the brief, as a README TODO |
| 14 | `test/fx-and-conversion-rules` | Tests for business rules 9 (FX and commission) and 12 (conversion rate) |
| 15 | `test/rule-6-and-8-coverage` | `latest_row_wins` custom generic test (rule 8), rule 6 tests, missing relationships; every one of 23 deliberate bugs now fails a test |
| 16 | `docs/legacy-report-latent-problems` | Three more problems of the old revenue report (17-19) |
| 17 | `docs/workflow-branch-table` | This table brought up to date |

## Why that order

1. **Staging first**, because every later rule depends on clean, deduplicated inputs with a known grain,
   and most of the data problems (five timestamp formats, re-sent rows, the offers schema change) surface
   while profiling the raw feeds.
2. **Core facts next**, because every metric Finance and Marketing ask for is an aggregate of `fct_clicks`
   and `fct_orders`. Getting the business rules and the incremental logic right once, in one place, made
   the marts thin.
3. **Marts, answers and the legacy report** after that, built on the facts, so the answers and the
   rebuilt report reconcile with each other by construction.
4. **Fixes and the second incremental model** once the whole flow worked end to end, so each change could
   be checked against a known-good build.
5. **Design notes, tooling and this file** last, once the design had settled.

## How I tested as I went

- After every branch, a full run on a fresh warehouse: `load-1`, `dbt build`, `load-2`, `dbt build`
  (no `--full-refresh`). Now `make ci` does exactly that, after linting.
- After batch 2, the incremental facts were compared row by row with a `--full-refresh` build: 0 rows
  different in either direction.
- Unit tests for the logic most likely to break (timestamp parsing, the bot rule at 9 and 10 clicks, a late
  click re-flagging an old minute, the attribution window edges, the incremental scope of `fct_orders`).
  The `fct_orders` scope test was checked to fail when the watermark filter is removed.
- Profiling queries against both batches to find the data issues listed in `DESIGN.md`.

**Done by hand that I would automate:** the incremental-versus-full-refresh comparison (a CI step after
`make ci`), the profiling queries (data tests or a profiling job), and reconciling `ANSWERS.md` with the
analyses (generate the answers from `dbt compile` output in CI).

## Code review, CI and releases in a team

- **Review:** every change is a pull request against `main` with at least one reviewer; a PR template
  would follow the sections of `docs/pull_requests/`. Changes to the facts or to business rules also need
  someone from Finance or Marketing to confirm the numbers.
- **CI:** `.github/workflows/ci.yml` runs pre-commit (SQLFluff included), `make ci` and `dbt docs generate`
  on every pull request. On Snowflake, CI would build only modified models and their children
  (`state:modified+` with `--defer` to production) in a per-PR schema on a zero-copy clone.
- **Releases:** merging to `main` deploys. The production job runs `dbt build` after each load; a change
  that needs a `--full-refresh` (for example a new bot threshold) says so in its PR and is released with a
  scheduled full refresh.
- **Reaching production:** branch, PR, green CI, review, merge, deploy job, then watch test results,
  freshness and row counts after the next load.

## How I spent my time

About 6 hours in total, close to the 5-6 hour time box.

| Activity | Time |
|---|---|
| Setup (Python, dbt, DuckDB, first load) | 30 min |
| Understanding what needed to be done: reading the brief and profiling the raw data, before building anything | 2 h |
| Staging and core models | 45 min |
| Macros | 15 min |
| Incremental models | 30 min |
| Testing | 1 h |
| Marts | 20 min |
| Legacy report audit | 15 min |
| Docs | 30 min |
| **Total** | **about 6 h 5 min** |

The largest single block went to understanding the brief and the data first. That is where the data issues in
`DESIGN.md` were found, and it is why the build itself went quickly.

## What I would do next

- Add the incremental-versus-full-refresh comparison to CI.
- Store money as `decimal` instead of floating point in the finance marts, so rebuilds are exact to the cent
  and beyond.
- Narrow what `fct_orders` reprocesses when a member has new clicks (same offer and window only).
- Make `stg_click_events` incremental if the click feed grows.
- Move to Snowflake as described in `DESIGN.md` section 7.
