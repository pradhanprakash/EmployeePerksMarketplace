# Employee Perks Marketplace: analytics with dbt and DuckDB

## Goal

An employee-perks marketplace works like this: employers buy a plan for their staff, members click on merchant
offers, and when a member buys something the affiliate network pays a commission. Part of that commission goes
back to the member's employer, depending on the employer's plan tier.

The goal of this project is one trustworthy set of models for the business: clicks, orders and net revenue,
with the rules written down, tested, and reproducible from raw files. Finance and Marketing should be able to
rely on the numbers, and anyone should be able to rebuild them from scratch.

The project is built as a dbt project on DuckDB, so it runs locally with no server.

**AI assistants and other tools** can help with the code. Every line should still be something you can explain
and change.

## Setup

### What to install

| Tool | Version | Check | How to install |
|---|---|---|---|
| Python | **3.10, 3.11 or 3.12** (dbt does not support newer versions yet) | `python3.12 --version` | macOS: `brew install python@3.12` · Windows: [python.org](https://www.python.org/downloads/) or `winget install Python.Python.3.12` · Ubuntu/Debian: `sudo apt install python3.12 python3.12-venv` |
| git | 2.30+ | `git --version` | macOS: `xcode-select --install` or `brew install git` · Windows: [git-scm.com](https://git-scm.com/download/win) · Linux: `sudo apt install git` |
| make | any | `make --version` | macOS: included with `xcode-select --install` · Linux: `sudo apt install make` · Windows: use WSL (recommended), or run the commands below by hand |

Everything else is a Python package that `make setup` installs into a local virtualenv from `requirements.txt`:
`dbt-core`, `dbt-duckdb` and `duckdb`. DuckDB is an embedded database: there is no server to install or start, and the
whole warehouse is the single file `warehouse.duckdb`. For linting and hooks you will also need `sqlfluff`,
`sqlfluff-templater-dbt` and `pre-commit`: add them to `requirements.txt`.

Optional: the [DuckDB CLI](https://duckdb.org/docs/installation/) (`brew install duckdb`) or any SQL client that opens
DuckDB files (DBeaver, DataGrip, VS Code with a DuckDB extension) to explore the data. Close it before running dbt:
DuckDB allows only one writer at a time.

### First run

```bash
make setup                 # creates .venv and runs dbt deps (make setup PYTHON=python3.12 if your default python is newer)
make load-1                # loads data/batch_1 into raw.* in warehouse.duckdb
source .venv/bin/activate  # Windows without WSL: .venv\Scripts\activate
export DBT_PROFILES_DIR=.  # Windows PowerShell: $env:DBT_PROFILES_DIR = "."
dbt build
```

Without make: `python3.12 -m venv .venv`, `.venv/bin/pip install -r requirements.txt`, `.venv/bin/dbt deps`, then
`.venv/bin/python scripts/load_batch.py 1` (and `2` later). `make reset` (or deleting `warehouse.duckdb`) starts over.

Data arrives in two batches, the way it would in production:

| Batch | Loaded at (`_loaded_at`) | Contains |
|---|---|---|
| 1 | 2026-04-01 06:00 | Everything known by end of March 2026 |
| 2 | 2026-05-01 06:00 | Everything new in April, **including late and re-sent data about earlier months** |

The project must give correct results after `make load-1 && dbt build`, and again after `make load-2 && dbt build`
**without** `--full-refresh`. `scripts/load_batch.py` stands in for the production loaders, so it is not changed.

## Raw data (schema `raw`)

Every raw table has `_batch_id` and `_loaded_at`. CSV columns are loaded as text; JSON is loaded as one document per row
(`payload`). Real feeds have problems, and finding and handling them is part of the work.

| Table | What it is |
|---|---|
| `raw.employers` | Employer master data. Full extract on every load. |
| `raw.employer_contracts` | Plan contracts per employer (`plan_tier`, `effective_from`, `effective_to`). Full extract on every load. |
| `raw.members_cdc` | Change log (CDC) of the members table: one row per insert (`I`), update (`U`) or delete (`D`), ordered by `_lsn`. |
| `raw.offers` | Offers from the merchant API (JSON). Full extract on every load. |
| `raw.click_events` | Web and app events (JSON), delivered at least once. |
| `raw.affiliate_transactions` | Affiliate network feed: one row each time an order's status changes. |
| `raw.fx_rates` | Daily FX rates, `usd_per_unit` = USD for one unit of `currency`. |

## Business rules

These rules define the metrics. Where the data and a rule disagree, the rule wins, and the disagreement is
written down.

1. **Time.** All reporting is in UTC. Event timestamps without a time zone are UTC; numeric ones are epoch milliseconds.
2. **Clicks** are events with `event_type = 'offer_click'`. An event can be delivered more than once; `event_id` identifies it.
3. **Bot clicks** are excluded from every metric. A click is a bot click if:
   - its user agent matches `bot|crawler|spider|headless` (case-insensitive), **or**
   - its actor (`member_id`, or `anonymous_id` when there is no member) has **10 or more** distinct clicks in the same
     UTC calendar minute. All of that actor's clicks in that minute are bot clicks.
4. A **valid click** is a click that is not a bot click and has an `offer_id` that exists in the offers data.
5. A member's **employer at a point in time** comes from the members change log. Deleted members keep their history.
6. An employer's **plan tier at a point in time** comes from its contracts. A contract applies from `effective_from`
   (inclusive) to `effective_to` (exclusive, empty = still active). If contracts overlap, the one with the later
   `effective_from` wins.
7. The **employer share** of commission depends on the plan tier: `basic` 0%, `plus` 10%, `premium` 20%.
8. An **order's status** is the status on its most recent row in the affiliate feed (`reported_at`). Only `approved`
   orders earn revenue.
9. **Commission** comes from the offer: either a percentage of the sale amount, or a flat USD amount per order. Sale
   amounts are converted to USD with the rate for the UTC date of `purchased_at`, or the most recent earlier rate when
   that date has none.
10. **Net revenue** = commission × (1 − employer share), using the plan tier of the member's employer at `purchased_at`.
    Revenue belongs to the month of `purchased_at`.
11. **Attribution.** An order belongs to the click in `click_id`. If `click_id` is empty, it belongs to the member's last
    valid click on the same offer in the 7 days up to and including `purchased_at`. Otherwise it is unattributed.
12. **Conversion rate** = attributed orders that are not `reversed` ÷ valid clicks by members, grouped by the plan tier
    at the time of the click.

## Models

### 1. Staging and core
- Sources with descriptions and freshness checks, and a staging model per raw table: typed, cleaned, deduplicated, one
  clearly documented grain each.
- History models: members' employer over time (from the change log) and employers' plan tier over time.
- `fct_clicks`: one row per click (deduplicated, UTC timestamp, bot flag and reason, valid flag).
- `fct_orders`: one row per order (current status, sale amount in USD, commission, employer share, net revenue,
  attributed click and how it was attributed).

### 2. Macros
Macros are used where they remove real duplication or hide tricky logic: at minimum one for event timestamp parsing.
The bot threshold (10 clicks a minute) and the attribution window (7 days) are configurable vars, so they can change
without editing SQL.

### 3. Incremental models
`fct_clicks` is incremental, and so is at least one other large or growing model. After batch 2 they must match a
`--full-refresh` exactly. The incremental strategy (keys, watermark, late data, redeliveries, and what could still go
wrong) is described in `DESIGN.md`.

### 4. Testing
- Generic tests on keys and relationships, and `accepted_values` where they make sense.
- Custom generic tests for checks that the built-in and `dbt_utils` tests can't express.
- Singular tests for business rules.
- dbt unit tests (`unit_tests:`) on the logic most likely to break: timestamp parsing, the bot rule and attribution.
- Each test is `error` or `warn` on purpose, and any test expected to fail on this data is explained.

### 5. Marts and answers
Marts for Finance and Marketing sit on top of the core models. Answers are recorded in `ANSWERS.md`, with the numbers
after both batches are loaded and the queries in `analyses/`:

- **Q1.** Net revenue (USD, 2 decimals) per month for January to April 2026, with gross commission and employer share.
- **Q2.** The 5 offers with the most valid clicks in March 2026, with their click counts.
- **Q3.** Conversion rate by plan tier for clicks in January to March 2026.
- **Q4.** How many orders could not be attributed to a click? And how many duplicate and bot clicks were removed?

### 6. Legacy report
`models/legacy/offer_revenue_report.sql` is the report Finance uses today. The goal is to replace it with a correct
version built on the models above, and to record every problem found in the old one.

### 7. Documentation
- Descriptions for models and key columns (`dbt docs generate` must work).
- `DESIGN.md`: layers and naming, the grain of each model, the incremental strategy, assumptions and data issues,
  and what it would take to run this on Snowflake in production (orchestration, environments, CI/CD, monitoring, cost).

## Engineering practices

- Work happens on feature branches, merged into `main` with `git merge --no-ff`. Branches are kept, not deleted.
- For each branch, a pull request description lives in `docs/pull_requests/<branch-name>.md`: what changed and why,
  how it was tested, what a reviewer should look at closely, and what is left for later.
- Small, focused commits with clear messages. No secrets or generated files in the repo (`warehouse.duckdb`,
  `target/`, `dbt_packages/`, `.venv/`, logs).
- SQL linting with SQLFluff, configuration committed, plus `pre-commit` hooks.
- `make ci` runs lint, loads both batches into a **fresh** warehouse, and runs `dbt build` after each. The CI workflow
  is in `.github/workflows/ci.yml`.
- Consistent style and naming throughout.

### WORKFLOW.md

`WORKFLOW.md` describes how the project is worked on: the branching and commit approach, the order things were built
in and why, how testing happens along the way, what is done by hand that should be automated, how code review, CI
and releases would work in a team, and what comes next.

## Known issues

Findings from a security review of the whole repository on 2026-12-06, re-checked later the same day against `main`.
None blocks running the project locally, but each is a TODO before this runs on real data.

**Checked and clean** (re-checked 2026-12-06)
- No secrets in the code or anywhere in the git history (keys, tokens, passwords, private keys).
- `pip-audit` reports no known vulnerabilities in the project's Python dependencies (`dbt-core` 1.12.8,
  `dbt-duckdb` 1.11.1, `duckdb` 1.5.6, `sqlfluff` 4.6.0, `sqlfluff-templater-dbt`, `pre-commit`) as resolved on
  2026-12-06. It does flag `pip` 24.0 itself, the version that `python3.12 -m venv` puts in `.venv`: that is a
  tool of the local environment, not a project dependency. Upgrade it with `.venv/bin/pip install -U pip`.
- Generated files (`warehouse.duckdb`, `target/`, `dbt_packages/`, `.venv/`, logs) are ignored by git.

**Open items**

| # | Severity | Finding | Where | What to do |
|---|---|---|---|---|
| 1 | Medium | Personal data is committed in the raw files: member emails in `members_cdc.csv` and IP addresses in `click_events`. They look synthetic (`example.com` emails, private `10.x` IPs), but real feeds would not be. | `data/` | Keep real extracts out of git. Mask or tokenise PII at load time, and restrict access to the `raw` schema. |
| 2 | Medium | `email_hash` is an unsalted MD5 of the lower-cased email. Anyone with a list of candidate emails can reverse it. | `macros/normalise.sql` (`hash_email`) | Use a keyed hash (HMAC-SHA256) with a secret from an environment variable, never committed. |
| 3 | Medium | `stg_click_events` keeps `ip_address`, though no model or metric uses it. | `models/staging/stg_click_events.sql` | Drop it, or truncate it (for example to /24) if bot detection ever needs it. |
| 4 | Low | `bot_user_agent_pattern` is pasted inside a quoted SQL string literal. A value containing `'` breaks the SQL or injects into it. Only someone who can pass `--vars` can set it. | `macros/bot_rule.sql` | Escape quotes in the macro, or validate the var against an allowed pattern. |
| 5 | Low | `load_batch.py` builds SQL with f-strings from file paths, so a path containing `'` breaks the query. It stands in for the production loaders and must not change. | `scripts/load_batch.py` | Production loaders should pass paths and values as bound parameters. |
| 6 | Low | Supply chain: GitHub Actions are pinned to tags, not commit SHAs. The workflow has no `permissions:` block, so its token gets the default permissions. Pre-commit hooks are pinned to tags. `requirements.txt` and `packages.yml` use version ranges with no lock file or hashes. | `.github/workflows/ci.yml`, `.pre-commit-config.yaml`, `requirements.txt`, `packages.yml` | Pin actions to SHAs and add `permissions: contents: read`. Lock Python dependencies with hashes (`pip-compile --generate-hashes`). Pin `dbt_utils` exactly. Add Dependabot or Renovate. |
| 7 | Low | Nothing stops a secret being committed: `.gitignore` has no `.env` pattern, and there is no secret-scanning hook. | `.gitignore`, `.pre-commit-config.yaml` | Ignore `.env*`. Add `detect-private-key` and `gitleaks` to pre-commit and CI. |
| 8 | Low | `warehouse.duckdb` holds all the data, PII included, unencrypted on disk, and CI uploads dbt artefacts. | local disk, CI | On Snowflake, use role-based access, masking policies on PII columns, and separate dev and prod roles. Keep the warehouse file out of shared folders. |
| 9 | Info | Dependency scanning is manual. | CI | Run `pip-audit` in CI on every pull request. |

## Next steps

Items the project needs before Finance and Marketing rely on it. They go beyond the core models above.

| # | Priority | What to do | Why |
|---|---|---|---|
| 1 | High | Month-end close for Finance: snapshot `fin_revenue_monthly` at each close, and report later changes to a closed month as an explained restatement. | Late and re-sent data correctly changes past months (batch 2 changes January to March). Without a close, the report still changes on re-run, only correctly. |
| 2 | High | Reconcile computed commission with the affiliate network's payment statements every month. | Today the numbers are only checked against the project's own rules. The network's statement is the only outside check that revenue is right. |
| 3 | High | Add the incremental versus `--full-refresh` comparison to `make ci`: rebuild into a second warehouse and diff every table. | It is the project's hardest guarantee, and so far it has only been checked by hand. |
| 4 | Medium | Keep money as `decimal` from end to end. `order_commission_usd`, `commission_usd`, `employer_share_usd` and `net_revenue_usd` are `DOUBLE` in `fct_orders`. | In the review, 65 of 389 rows of `fin_offer_revenue_monthly` differed by about 1e-13 USD between the incremental run and a full refresh, because floats were summed in a different order. Harmless at 2 decimals, but it breaks exact reconciliation. |
| 5 | Medium | End the `int_fx_rates_daily` grid at the last date that is needed rather than `current_date`, and add a warn test when an order uses a rate older than a few days. | The grid runs to today, so on 2026-12-06 the last published rate (2026-04-30) is carried forward 220 days with no warning. |
| 6 | Medium | Commit the `package-lock.yml` that `dbt deps` writes, and give `make setup` a way to install `dbt_utils` without dbt Hub (for example a git package source). | `packages.yml` resolves a version range at install time and needs `hub.getdbt.com`. Where that host is blocked, `make setup` fails. |
| 7 | Medium | Volume and anomaly checks on every load: rows per source per batch, the share of bot clicks, unattributed orders and filled FX days, with thresholds. | `DESIGN.md` lists these as monitoring, but nothing computes them yet. A half-empty feed would pass every current test. |
| 8 | Medium | Enforce the governance principles in code: `contract: enforced: true` on the finance and marketing marts, `meta.owner`, dbt groups with `access: public` only on marts, and exposures for the Finance report and the Marketing dashboard. | The governance principles name owners and contracts, but nothing in the project enforces them yet. |
| 9 | Low | Make source freshness useful: run `dbt source freshness` in the scheduled production job with alerts. | On this static data every source reports `ERROR STALE`, so the check runs nowhere today. |
| 10 | Low | Write a definitions note for Finance and Marketing before the switch: what changed from the old report (pending orders excluded, FX, employer share, deduplication, bots), and that April is provisional. | Every historical number in the new report is lower than in the old one. Users should hear why before they see it. |
| 11 | Low | Add a `make` target and a short runbook for changing the bot threshold, bot user-agent pattern or attribution window, with the `--full-refresh` of both facts that the change needs. | Changing those vars leaves stored rows computed with the old values until someone runs a full refresh. |

## Governance principles

How this project should be governed once it runs in production for Finance and Marketing.

1. **Data ownership.** Every layer has a named owner. Data engineering owns `raw`, staging and the core facts
   (`fct_clicks`, `fct_orders`). Finance owns the revenue marts (`fin_*` and the offer revenue report) and
   Marketing owns the click and conversion marts (`mkt_*`). Owners approve changes to their models and answer
   questions about their numbers.
2. **Changing business rules.** The business rules above change only with sign-off from the team that owns the
   affected marts, recorded in the pull request. Changing the bot threshold, the bot user-agent pattern or the
   attribution window (`dbt_project.yml` vars) also needs a planned `--full-refresh` of both facts, because rows
   already stored were computed with the old values.
3. **Access and PII.** Least-privilege roles: analysts read marts, only pipelines and data engineers read `raw`
   and staging. PII (member emails, IP addresses) is masked or tokenised, and raw data is kept only as long as
   an agreed retention period. The open items in the known issues section are the starting backlog.
4. **Data contracts and quality.** Each feed has a written contract (columns, types, keys, delivery schedule)
   checked on arrival. Every test failure has an owner and a response time: `error` tests block the release and
   are fixed the same day; `warn` tests are reviewed at least weekly and either fixed or explained.
5. **Change management.** Every change goes through a pull request reviewed by a second engineer, and CI
   (`make ci`) must pass before merge. Releases are versioned and tagged, and `DESIGN.md`, model descriptions
   and these rules are updated in the same pull request as the code they describe.
