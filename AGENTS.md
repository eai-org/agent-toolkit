# Agent Toolkit Guide

A collection of reusable skills and rules for AI agents (Claude Code and similar). Everything must
be self-contained and generic — reusable in any project — so avoid project-specific logic or
assumptions. Rules are opt-in: a skill must work correctly with no rules installed, so never fix
or extend a skill by adding a rule it depends on.

Test harnesses live in `test/<name>/` — repo-internal, never installed; their `runs/` output dirs
are gitignored. Three have a command in `.agents/skills/`, repo-internal too:
`/cheap-model-test <name>` tests a skill or rule on a cheaper model; `/model-sweep` also fixes
what fails and opens PRs; `/quality-sweep` has a strong model read skills, rules, docs and scripts
and opens PRs for the improvements that are safe to apply. The two sweeps start only when the repo
owner types them, never both at once on the same item. Planning documents go in `.agents/plans/`
(gitignored).

`/merge-check <PR number or branch>...`, repo-internal too, tells whether the owner's own PRs or
branches can be merged, several at the same time; after a yes, or with `autoaccept`, it also fixes
what it recommends to fix, pushes, and resolves review bots' threads. It runs only when asked, never
on its own after a PR is opened or pushed to.
`bash test/merge-check/run.sh` tests its scripts.

`workflow-band/` is a Claude Code mod with its tests inside it: run them with `claude plugin test .`
from the repo root, validate with `claude plugin validate .`.

## Docs

- [docs/authoring-conventions.md](docs/authoring-conventions.md) — read before editing any skill,
  rule, doc, manifest or install script.
- [docs/importance.md](docs/importance.md) — how much each skill matters; read before reviewing,
  testing or editing a skill or rule.
- [docs/core-philosophy.md](docs/core-philosophy.md) — the five pillars and their litmus test;
  read before creating or redesigning a skill or rule (or reviewing a PR that does), or when
  brainstorming toolkit direction.
- [docs/contributor-setup.md](docs/contributor-setup.md) — how this repo is wired for agents; read
  when hooking a new agent up to it.
