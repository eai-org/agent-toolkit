# model sweep

Runs the [cheap-model test](../cheap-model-test/README.md) on many skills and rules, fixes what
fails, and opens one small pull request per skill or rule.

## How to use it

Open a Claude Code session in the main checkout of this repo, in auto mode, and type:

```
/model-sweep grill-me handover
```

With no name, it takes every skill and rule, the docs and the install scripts. When your usage
limit gets close, it stops and says what is left. The next `/model-sweep` starts with those.
To set a lower limit, add it to the command, such as `up to 65%`: the whole sweep then ends at or
below 65% of your weekly usage.

Then you can leave. The session asks nothing until it is done. At the end it answers in the chat
with the pull requests to review, what it could not test, and one question for each problem that
needs your decision.

**Typing the command is your permission** for this sweep to create branches, push them and open
pull requests without asking again. Only the repo owner should start one. It never merges, never
force-pushes and never pushes to `main`.

## What it changes

It keeps the fix for a failed task only when that task then passes twice in a row and no other task
got worse. No change may alter what the skill does on the strong model. So it may:

- reword an unclear sentence;
- write down what the strong model already does without being told;
- cut text that Haiku does not need;
- fix a plain mistake, such as a broken link.

It never adds a new rule, step or question, and never changes an output format, a file name or what
a skill description says. It edits only markdown files and `openpack.json`.

## Good to know

- It tests the version on `origin/main`, not your local changes. For those, use
  `/cheap-model-test`.
- It leaves out a skill or rule that already has an open pull request.
- How much a skill matters guides how much the sweep tests it and what it fixes: see
  [docs/importance.md](../../docs/importance.md).
- No agent uses a more expensive model than your session's. The tests need Opus, so a sweep
  started on a cheaper model stops at once.
- It does not start while a [quality sweep](../quality-sweep/README.md) is running on one of the
  same skills, because both would open pull requests on it.
- It opens each pull request as soon as that skill is done. If the sweep stops halfway, you keep
  the finished ones.
- The full report is in `test/model-sweep/runs/<date>/report.md`, which git ignores.

[MODEL-SWEEP.md](MODEL-SWEEP.md) holds the full procedure for agents.
