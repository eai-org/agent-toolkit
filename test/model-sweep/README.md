# model sweep

Runs the [cheap-model test](../cheap-model-test/README.md) over many skills and rules, fixes what
it can prove, and opens one small pull request per skill or rule. The cheap-model test checks one
skill or rule on Haiku and edits nothing. The sweep is the tool that also edits.

This page is the short version for a person. The full procedure, for the agent session that runs
the sweep, is in [MODEL-SWEEP.md](MODEL-SWEEP.md).

## What it does

You give the sweep a scope: some skills and rules by name, `docs`, `install-scripts`, or
`everything`. For each skill or rule in scope, one agent works in its own git worktree. It writes
tasks, runs the cheap-model test, and tries up to 3 fixes for each confirmed failure.

A fix is kept only when all of these hold:

- the failing task passes twice in a row after the fix;
- no other task got worse;
- the skill or rule still behaves the same on the strong model.

So the sweep may do these things:

- reword an unclear sentence without changing its rule;
- spell out what the strong model already does on its own;
- cut text that Haiku does not need;
- fix a plain defect, such as a broken link or a skill that disagrees with `openpack.json`.

It never adds a new rule, step or question to the user, and never changes an output format, a file
name or a skill description. It edits only markdown files and `openpack.json`.

At the end it opens one pull request per changed skill or rule, plus one shared pull request for
docs fixes, and writes one report. It never merges, never force-pushes and never pushes to `main`.

## How to use it

Only the repo owner starts a sweep, because it commits, pushes and opens pull requests without
asking again.

1. Start a session in the main checkout, in permission mode `auto`. A Bash sandbox may be on.
2. Paste this prompt with the scope filled in:

   ```
   Run the model sweep in test/model-sweep/MODEL-SWEEP.md. Scope: <skill and rule names, docs, install-scripts, or everything>.
   For this sweep I allow you, without asking me again, to: create the sweep's git worktrees and branches; commit on those branches; push those branches to origin; open pull requests for them, with descriptions I have not read; and remove the sweep's own worktrees and local branches at the end. Never push to main, never merge, never force-push.
   ```

3. Wait for it to end. It asks nothing on the way. If the permission paragraph is missing from
   your own message, the session stops before it does anything.
4. Review the pull requests it opened, and read the report in
   `test/model-sweep/runs/<prefix>/report.md`. The `runs/` folder is gitignored.

A sweep and its test runs use the same usage limit of your account. When the limit gets close, the
sweep stops starting new work and writes the report with what it did not test.

## The report

- One line per changed skill or rule, with its word count before and after.
- The cost per skill or rule.
- What was not tested, and why.
- A "Not fixed" list: the failures the sweep found and could not fix within the limits above. The
  next sweep reads this list and tests each of its items again.
