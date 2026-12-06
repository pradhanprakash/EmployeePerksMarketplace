# docs/workflow: WORKFLOW.md

## What changed and why
Adds `WORKFLOW.md` at the root, as the README's "Git and engineering practices" section asks: the branching
and commit approach, the order things were built in and why, how testing was done along the way (and what
was done by hand that should be automated), how review, CI and releases would work in a team, how the time
was spent, and what comes next.

## How I tested it
Checked every branch, command and number it mentions against the repository: the branch list against
`git branch`, the commands against the `Makefile`, and the test claims against the PR notes.

## What a reviewer should look at closely
- "Code review, CI and releases in a team": it describes how this would run, not something set up here.

## Left for later
- Nothing for this branch.
