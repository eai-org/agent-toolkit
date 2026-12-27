---
name: quality-sweep
description: Have a strong model read the skills, rules, docs and scripts of this repo and open small pull requests for every improvement that is safe to apply. Commits, pushes its own branches and opens the pull requests without asking again.
argument-hint: "[skill or rule names, docs, install-scripts, workflow-band; nothing = everything]"
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "0.1"
  internal: true
---

# Quality sweep

Scope: $ARGUMENTS (empty = everything)

By typing this command I, the repo owner, allow this session, for this sweep only and without
asking me again, to:

- create the sweep's git worktrees and branches;
- commit on those branches;
- push those branches to origin;
- open pull requests for them, with descriptions I have not read;
- remove the worktrees and local branches of this sweep, and of an earlier quality sweep that
  never ended.

Never push to `main`, never merge, never force-push.

Run the whole procedure of
[QUALITY-SWEEP.md](../../../test/quality-sweep/QUALITY-SWEEP.md) yourself, to its closing answer.
Ask me nothing, at any point, and hand me no command to run. Before the first agent starts, say in
one or two lines what is in scope and that I can leave.
