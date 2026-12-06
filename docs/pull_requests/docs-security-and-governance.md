# docs/security-and-governance: refreshed security review and future governance principles

## What changed and why
- **Security section refreshed.** The security review in `README.md` was re-checked against the final `main`:
  no secrets in the code or git history, and `pip-audit` finds no known vulnerabilities in the project's
  dependencies. It does flag `pip` 24.0 in the local `.venv`, which is noted with how to upgrade it. The nine
  findings are unchanged and still open; this branch documents them and fixes none.
- **Future governance principles added.** A new `README.md` section on data ownership, changing business rules,
  access and PII, data contracts and quality, and change management.

## How I tested it
- Re-ran everything on a fresh clone of the bundle: batch 1 `dbt build` (160 pass, 5 warn, 0 errors), batch 2
  `dbt build` without `--full-refresh` (164 pass, 1 warn, 0 errors), all 7 unit tests, `dbt docs generate`,
  `make ci` and `pre-commit run --all-files`: all pass.
- Re-ran `pip-audit` and a search of the full git history for secrets.

## What a reviewer should look at closely
- Whether the owners and response times in the governance section match how the teams want to work.

## Left for later
- The nine security TODOs.
