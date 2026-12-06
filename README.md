# Perkline: Senior Data Engineer take-home (dbt + DuckDB)

> **Note:** I briefly used a GitHub repository during development, which went against the brief's instruction to keep the work local. It has since been deleted.

Perkline runs an employee-perks marketplace. Employers buy a Perkline plan for their staff, members click on merchant
offers, and when a member buys something the affiliate network pays Perkline a commission. Part of that commission
goes back to the member's employer, depending on the employer's plan.

Finance does not trust the current revenue report, and Marketing wants reliable click numbers. You are the first data
engineer on the project: build the dbt project that turns the raw data into models both teams can rely on.

**Time box:** plan for about 5-6 hours. We would rather see fewer things done well than everything done halfway. If
you run out of time, write down what you would do next and why.

**AI assistants and other tools** are allowed. You must be able to explain and change every line in the follow-up.

> **Confidential: keep everything local.** This assessment and its data are confidential. Do **not** push it, or
> anything derived from it, to GitHub, GitLab, Bitbucket or any other hosted service, public or private, and do not
> share it. Work in a local git repository only and send your work back as described in [Submitting](#submitting).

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
`sqlfluff-templater-dbt` and `pre-commit`: add them to `requirements.txt` yourself.

Optional: the [DuckDB CLI](https://duckdb.org/docs/installation/) (`brew install duckdb`) or any SQL client that opens
DuckDB files (DBeaver, DataGrip, VS Code with a DuckDB extension) to explore the data. Close it before running dbt:
DuckDB allows only one writer at a time.

### First run

```bash
git init && git add . && git commit -m "Initial commit: assessment as received"   # keep this first commit unchanged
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

Your project must give correct results after `make load-1 && dbt build`, and again after `make load-2 && dbt build`
**without** `--full-refresh`. `scripts/load_batch.py` stands in for the production loaders: do not change it.

## Raw data (schema `raw`)

Every raw table has `_batch_id` and `_loaded_at`. CSV columns are loaded as text; JSON is loaded as one document per row
(`payload`). Expect the kind of problems real feeds have. Finding and handling them is part of the exercise.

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

These are agreed with Finance and Marketing. Where the data and a rule disagree, follow the rule and say so.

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

## What to build

### 1. Staging and core models
- Sources with descriptions and freshness checks, and a staging model per raw table: typed, cleaned, deduplicated, one
  clearly documented grain each.
- History models: members' employer over time (from the change log) and employers' plan tier over time.
- `fct_clicks`: one row per click (deduplicated, UTC timestamp, bot flag and reason, valid flag).
- `fct_orders`: one row per order (current status, sale amount in USD, commission, employer share, net revenue,
  attributed click and how it was attributed).

### 2. Macros
Write and use macros where they remove real duplication or hide tricky logic. At minimum, one for the event timestamp
parsing and one more of your choice. The bot threshold (10 clicks a minute) and the attribution window (7 days) will
change: make them configurable without editing SQL.

### 3. Incremental models
`fct_clicks` must be incremental, and so must at least one other large or growing model. After batch 2 they must match
a `--full-refresh` exactly. Explain your strategy (keys, watermark, late data, redeliveries, what could still go wrong)
in `DESIGN.md`.

### 4. Testing
- Generic tests on keys and relationships, and `accepted_values` where they make sense.
- At least two **custom generic tests** of your own, testing something the built-in and `dbt_utils` tests can't.
- At least one **singular test** checking a business rule.
- At least one **dbt unit test** (`unit_tests:`) on the logic most likely to break: timestamp parsing, the bot rule or
  attribution.
- Choose `error` vs `warn` deliberately, and explain any test you expect to fail on this data.

### 5. Marts and answers
Build marts for Finance and Marketing, then answer these in `ANSWERS.md`, with the numbers after both batches are
loaded and the queries in `analyses/`:

- **Q1.** Net revenue (USD, 2 decimals) per month for January to April 2026, with gross commission and employer share.
- **Q2.** The 5 offers with the most valid clicks in March 2026, with their click counts.
- **Q3.** Conversion rate by plan tier for clicks in January to March 2026.
- **Q4.** How many orders could not be attributed to a click? And how many duplicate and bot clicks did you remove?

### 6. The legacy report
`models/legacy/offer_revenue_report.sql` is what Finance uses today. Replace it with a correct version built on your
models, and list every problem you found in the old one in your pull request.

### 7. Documentation
- Descriptions for models and key columns (`dbt docs generate` must work).
- `DESIGN.md`: layers and naming, the grain of each model, the incremental strategy, assumptions and data issues you
  found, and what you would change to run this on Snowflake in production (orchestration, environments, CI/CD,
  monitoring, cost).

## Git and engineering practices

We review your git history as closely as your SQL. Because everything stays local (no GitHub or similar), you show
your workflow through the repository itself and through written notes.

- Keep the first commit (the assessment as received) unchanged, so we can diff your work against it.
- Work on feature branches and merge them into `main` with `git merge --no-ff`, as if each branch were a pull request.
  Keep the branches (don't delete them). We expect **at least three** branches of a reviewable size.
- For each of those branches, write the pull request you would have opened, in `docs/pull_requests/<branch-name>.md`:
  what changed and why, how you tested it, what a reviewer should look at closely, and what is left for later.
- Small, focused commits with clear messages. No secrets or generated files in the repo (`warehouse.duckdb`, `target/`,
  `dbt_packages/`, `.venv/`, logs).
- SQL linting (for example SQLFluff) with the configuration committed, plus `pre-commit` hooks.
- A `make ci` target (or script) that runs what CI would: lint, load both batches into a **fresh** warehouse, and run
  `dbt build` after each. It must pass on your machine. Also include the CI workflow file you would use (for example
  `.github/workflows/ci.yml`): it won't run anywhere, we will read it.
- Consistent style and naming throughout.

### WORKFLOW.md

Write `WORKFLOW.md` at the root of the repo telling us how you worked:
- Your branching and commit approach, and the order you built things in (and why that order).
- How you tested as you went, and anything you did by hand that you would automate.
- How you would run code review, CI and releases for this project in a team, and how a change reaches production.
- Roughly how you spent your time, and what you would do next.

## Submitting

Send us a git bundle: one file with your whole repository, every branch and its full history.

```bash
git bundle create perkline-<your-name>.bundle --all
git bundle verify perkline-<your-name>.bundle     # should end with "is okay"
```

Send the `.bundle` file by email or through the file-sharing link we gave you, and nowhere else. If it is large, check
that you haven't committed `warehouse.duckdb`, `target/`, `dbt_packages/` or `.venv/`.

We open it with `git clone perkline-<your-name>.bundle perkline` and run `make setup` and `make ci`, so check that both
work from a fresh clone before you send it. Delete your local copies of the assessment once the hiring process ends.

## The follow-up interview (45 minutes)

You walk us through your solution: how the data flows from raw to the answers, how you handled the incremental
models and the data problems you found, and how you worked (`WORKFLOW.md` and your branches). Expect questions as you
go. We are most interested in:

- **Trade-offs:** the choices you made, the alternatives you considered, and why you picked what you did.
- **What you would improve with more time:** what you left out or would do differently, and why it matters.

## TODO: Security

Findings from a security review of the whole repository on 2026-12-06: code, data, configuration, git history,
CI and dependencies, re-checked later the same day against the final `main`. None blocks running the project
locally; each is a TODO before this runs on real data. All nine findings are still open.

**Checked and clean** (re-checked 2026-12-06)
- No secrets in the code or anywhere in the git history (keys, tokens, passwords, private keys).
- `pip-audit` reports no known vulnerabilities in the project's Python dependencies (`dbt-core` 1.12.8,
  `dbt-duckdb` 1.11.1, `duckdb` 1.5.6, `sqlfluff` 4.6.0, `sqlfluff-templater-dbt`, `pre-commit`) as resolved on
  2026-12-06. It does flag `pip` 24.0 itself, the version that `python3.12 -m venv` puts in `.venv`: that is a
  tool of the local environment, not a project dependency. Upgrade it with `.venv/bin/pip install -U pip`.
- Generated files (`warehouse.duckdb`, `target/`, `dbt_packages/`, `.venv/`, logs) are ignored by git.

**TODO**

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

## TODO: Beyond the brief

From an independent review of the final bundle on 2026-12-06: a fresh clone, `make setup`, batch 1 then batch 2
into a fresh warehouse with `dbt build` after each, a `--full-refresh` comparison, and Q1-Q4 recomputed from
`raw.*` with separate SQL. Every requirement of the brief is met and every number in `ANSWERS.md` reproduces.
The items below are not asked for by the brief, but the project needs them before Finance and Marketing rely on
it. The security items are in the section above and are not repeated here.

| # | Priority | What to do | Why |
|---|---|---|---|
| 1 | High | Month-end close for Finance: snapshot `fin_revenue_monthly` at each close, and report later changes to a closed month as an explained restatement. | Late and re-sent data correctly changes past months (batch 2 changes January to March). Finance's complaint about the old report was that old months change on re-run. Without a close, the new report still does that, only correctly. |
| 2 | High | Reconcile computed commission with the affiliate network's payment statements every month. | Today the numbers are only checked against the project's own rules. The network's statement is the only outside check that revenue is right. |
| 3 | High | Add the incremental versus `--full-refresh` comparison to `make ci`: rebuild into a second warehouse and diff every table. | It is the brief's hardest guarantee, and so far it has only been checked by hand. This review found 0 differing rows in `fct_clicks` and `fct_orders`. |
| 4 | Medium | Keep money as `decimal` from end to end. `order_commission_usd`, `commission_usd`, `employer_share_usd` and `net_revenue_usd` are `DOUBLE` in `fct_orders`. | In this review, 65 of 389 rows of `fin_offer_revenue_monthly` differed by about 1e-13 USD between the incremental run and a full refresh, because floats were summed in a different order. This is harmless at 2 decimals, but it breaks exact reconciliation and exact diffs. |
| 5 | Medium | End the `int_fx_rates_daily` grid at the last date that is needed rather than `current_date`, and add a warn test when an order uses a rate older than a few days. | The grid runs to today, so on 2026-12-06 the last published rate (2026-04-30) is carried forward 220 days with no warning, and the table changes with the day it is built. |
| 6 | Medium | Commit the `package-lock.yml` that `dbt deps` writes, and give `make setup` a way to install `dbt_utils` without dbt Hub (for example a git package source). | `packages.yml` resolves a version range at install time and needs `hub.getdbt.com`. Where that host is blocked, as in this review's sandbox, `make setup` fails, and `dbt_utils` 1.4.2 had to be installed by hand. |
| 7 | Medium | Volume and anomaly checks on every load: rows per source per batch, the share of bot clicks, unattributed orders and filled FX days, with thresholds. | `DESIGN.md` section 7 lists these as monitoring, but nothing computes them yet. A half-empty feed would pass every current test. |
| 8 | Medium | Enforce the governance principles in code: `contract: enforced: true` on the finance and marketing marts, `meta.owner`, dbt groups with `access: public` only on marts, and exposures for the Finance report and the Marketing dashboard. | The governance principles name owners and contracts, but nothing in the project enforces them. Exposures were left for later in the legacy report pull request. |
| 9 | Low | Make source freshness useful: run `dbt source freshness` in the scheduled production job with alerts. | On this static data every source reports `ERROR STALE`, so the check runs nowhere today. |
| 10 | Low | Write a definitions note for Finance and Marketing before the switch: what changed from the old report (pending orders excluded, FX, employer share, deduplication, bots), and that April is provisional. | Every historical number in the new report is lower than in the old one. Users should hear why before they see it. |
| 11 | Low | Add a `make` target and a short runbook for changing the bot threshold, bot user-agent pattern or attribution window, with the `--full-refresh` of both facts that the change needs. | Changing those vars leaves stored rows computed with the old values until someone remembers to run a full refresh. |

## Future governance principles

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
   an agreed retention period. The open items in the security section are the starting backlog.
4. **Data contracts and quality.** Each feed has a written contract (columns, types, keys, delivery schedule)
   checked on arrival. Every test failure has an owner and a response time: `error` tests block the release and
   are fixed the same day; `warn` tests are reviewed at least weekly and either fixed or explained.
5. **Change management.** Every change goes through a pull request reviewed by a second engineer, and CI
   (`make ci`) must pass before merge. Releases are versioned and tagged, and `DESIGN.md`, model descriptions
   and these rules are updated in the same pull request as the code they describe.
