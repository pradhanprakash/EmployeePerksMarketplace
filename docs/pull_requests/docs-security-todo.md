# docs/security-todo: security review findings in the README

## What changed and why
Maya asked for a security review of the whole codebase before the final bundle, with the findings added as a
TODO section in `README.md`. The section lists what was checked and is clean, then 9 findings with severity,
location and the fix. Nothing in the code changes on this branch. The fixes are left as TODOs so each can be
decided on its own.

## How I tested it
- Searched the working tree and every commit in the history for keys, tokens, passwords and private keys:
  none found.
- `pip-audit -r requirements.txt`: no known vulnerabilities.
- Read every model, macro, script, the Makefile, the profile, the CI workflow and the pre-commit config for
  injection, PII handling and supply-chain risks.

## What a reviewer should look at closely
- Finding 2 (unsalted email hash).

## Left for later
- All 9 TODOs.
