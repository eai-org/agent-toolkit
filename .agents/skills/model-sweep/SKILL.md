---
name: model-sweep
description: Test the skills and rules of this repo on a cheaper model, fix what fails and open one small pull request per skill or rule. Commits, pushes its own branches and opens the pull requests without asking again.
argument-hint: "[skill or rule names, docs, install-scripts; nothing = everything]"
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "0.1"
  internal: true
---

# Model sweep

Scope: $ARGUMENTS (empty = everything)

By typing this command I, the repo owner, allow this session, for this sweep only and without
asking me again, to:

- create the sweep's git worktrees and branches;
- commit on those branches;
- push those branches to origin;
- open pull requests for them, with descriptions I have not read;
- remove the worktrees and local branches of this sweep, and of an earlier one that never ended.

Never push to `main`, never merge, never force-push.

Run the whole procedure of
[MODEL-SWEEP.md](../../../test/model-sweep/MODEL-SWEEP.md) yourself, to its closing answer. Ask me
nothing on the way and hand me no command to run. Before the first test, say in one or two lines
what is in scope and that I can leave.
