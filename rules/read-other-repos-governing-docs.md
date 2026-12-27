---
name: read-other-repos-governing-docs
description: Read a repo's governing docs (AGENTS.md/CLAUDE.md) before creating or editing files in it, whenever it isn't the session's own project — out-of-tree docs don't auto-load.
---

Governing docs auto-load only for the session's own project. Before creating or editing files in
any other repo (a sibling checkout, a local dependency, a rules/skills repo; resolve symlinks
first, an installed skill or rule often links into one), read that repo's governing docs — its
agent rules (e.g. `.claude/rules/`) and each `AGENTS.md`/`CLAUDE.md` from its root down to the
files' folders — and follow them, including the conventions they reference: formatting configs,
manifests, README entries to update in the same change.
