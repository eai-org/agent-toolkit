---
name: plans-directory
description: Where to save planning documents.
---

Save planning documents — plan, design, requirements, investigation, etc. — in the project's
planning directory: the one named in its governing docs (AGENTS.md, …) or already unambiguously in
use. When none is evident, fall back to the project-relative `.agents/plans/`.

Each task gets a kebab-case slug (`some-task`); if bound to a ticket (Jira, GitHub, ADO, …), prefix
the ticket id (`1234-some-task`). Each slug gets its own directory, and each document an UPPERCASE
type suffix naming its kind:

```
.agents/plans/1234-some-task/1234-some-task.PLAN.md
.agents/plans/1234-some-task/1234-some-task.REQUIREMENTS.md
```

Related tickets that hang off one parent/epic may instead share that parent's directory, each
document keeping its own `<id>-<slug>` base.

The planning directory is one per repository, not per checkout. From a linked git worktree
(`git rev-parse --path-format=absolute --git-dir --git-common-dir` prints two different paths), a
planning directory where git ignores every new document lives in the main checkout — the first line
of `git worktree list` — never in the worktree, where a fresh copy silently forks the task's docs.
Cannot write there (sandbox, permissions) → ask, e.g. for one unsandboxed write; the copy is never
the fallback. Any other tracked directory, and any tracked document, is the branch's own and stays
in the worktree.
