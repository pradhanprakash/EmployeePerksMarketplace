# docs/workflow-branch-table: WORKFLOW.md lists every branch

## What changed and why
A check of the brief's "Git and engineering practices" section found that the branch table in `WORKFLOW.md`
stopped at the 8 branches that existed when it was written, out of the 16 on `main`. This branch adds the
other 8, plus this one, in merge order, and adds the `test/` prefix to the naming rule. No code changes.

## How I tested it
- The table order matches `git log --first-parent --reverse main` merge by merge, and each row matches its
  pull request note in `docs/pull_requests/`.
- `make ci` on a fresh warehouse passes.

## What a reviewer should look at closely
- The time-spent section is unchanged. It covers the original work only, and hours for the later review work
  have not been given.

## Left for later
- Time spent on the review work, if Maya provides it.
