# quality sweep

A strong model reads the skills, rules, docs and scripts of this repo with care and improves
them. For each improvement that is safe to apply, it opens a small pull request. Most of the
toolkit was written with weaker models than today's, so a careful read by a stronger model finds
things to fix.

The [model sweep](../model-sweep/README.md) finds problems by running each skill on a cheaper
model. The quality sweep finds them by reading. It uses the
[cheap-model test](../cheap-model-test/README.md) only to prove that a change does not make a
skill worse on a cheaper model.

## How to use it

Open a Claude Code session in the main checkout of this repo, in auto mode, on the strongest
model you have, and type:

```
/quality-sweep grill-me handover
```

With no name, it takes every skill and rule, the docs, the install scripts and the workflow band.
When your usage limit gets close, it stops and says what is left. The next `/quality-sweep`
with no name starts with those. To set a lower limit, add it to the command, such as
`up to 65%`: the whole sweep then ends at or below 65% of your weekly usage.

Then you can leave. The session never asks you anything, not even at the end. Its last answer
lists the pull requests to review, what could not run, and what the sweep cost.

**Typing the command is your permission** for this sweep to create branches, push them and open
pull requests without asking again. Only the repo owner should start one. It never merges, never
force-pushes and never pushes to `main`.

Do not start it while a model sweep or another quality sweep is running on one of the same skills
or other parts. It checks this itself, and if one is, it stops and says so.

## What it changes

It may change anything, small or large, as long as no user of the toolkit gets a regression or a
bad surprise. After a change, a skill still does what it did. A small difference is fine when a
user who notices it would call it a fix.

An edit is pushed only when it passes all of these:

- Two other agents judge it without knowing why it was made. Each lists what an agent would now
  do differently, and whether that could hurt or surprise a user. If one of the two refuses the
  edit, it is undone. A small fix that comes from the self-review skips these two agents: the
  self-review runs again on it instead.
- For a skill or a rule, the cheap-model test runs before and after the change. No task may get
  worse.
- For a script, its test harness must pass.
- The checks of the model sweep: the check scripts and a self-review.

## What it does not change

An idea that would change what a skill is for, or how you work with it, is not applied. Examples
are a new question to the user, a different default, or another output file name. The sweep
writes these ideas to one file, `test/quality-sweep/runs/ideas.md`, with the most useful ones
first. Git ignores that file, and nothing waits for you to read it.

A problem that people rarely meet is left alone, unless its fix adds at most a few words or a line
of code, or the problem can lose data or leak a secret.

## Good to know

- It works on the version on `origin/main`, not on your local changes.
- No agent uses a more expensive model than your session's. The tests need Opus, so a sweep
  started on a cheaper model stops at once.
- Before the first skill, it writes a notes file: the principles and conventions of this repo,
  the patterns the skills share, and practices for skills found on the web. Every agent that
  finds, fixes or judges reads these notes first. Later sweeps keep the file and only update it.
- It keeps copies of the articles of our publication in `test/quality-sweep/runs/articles/` and
  adds new ones from the publication's feed. Git ignores them, because they are copies of
  published articles.
- How much a skill matters guides how careful the sweep is with it and how much testing it gets:
  see [docs/importance.md](../../docs/importance.md).
- A skill with an open pull request is still read. The sweep leaves alone what that pull request
  changes.
- When a fix needs two skills to change together, both go into one pull request.
- A fix that cannot be made now, for example because an open pull request changes the same lines,
  is kept in `test/quality-sweep/runs/waiting.md`. The next sweep starts with that list.
- It opens each pull request as soon as that skill is done. If the sweep stops halfway, you keep
  the finished ones.
- The full report is in `test/quality-sweep/runs/quality-sweep-<date>/report.md`, which git
  ignores.

[QUALITY-SWEEP.md](QUALITY-SWEEP.md) holds the full procedure for agents, and
[config.json](config.json) names the model of each agent.
