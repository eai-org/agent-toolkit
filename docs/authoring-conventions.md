# Authoring conventions

How to write and edit this repo's artifacts — skills, rules, docs, manifests, install scripts.

## Framing

Frame rules and skills as agent- and model-agnostic: describe what they do, not tied to a specific
agent (e.g. "for Claude Code") or model. Install instructions may still name agent-specific paths
(e.g. `~/.claude/skills/`) — that's the install mechanism, not the content's framing.

New skills ship at version `0.1` as a trial; bump to `1.0` only after a successful real-world run.
Every other change bumps the last component, unless an uncommitted bump is already pending or the
branch already raised it against `main`.

`.claude-plugin/plugin.json` and its marketplace entry carry no `version` on purpose: installs then
track the commit SHA, so every push is an update. Ignore the missing-version warning from
`claude plugin validate`.

## Credits

A skill adapted from someone else's work credits its source in its frontmatter, never as `metadata.author`:

```yaml
metadata:
  credits:
    skill: <upstream skill name>
    author: <name>
    organisation: <only when there is one>
    url: "<upstream SKILL.md URL>"
```

Its `README.md` entry ends "Adapted from [<author>'s <skill>](<upstream repo root>) (<license>,
copyright <year> <holder>)": the repo root, never a deep link, so upstream moves can't break it.

When the upstream `git log` shows the author's email, the commit adding the skill ends with a
`Co-authored-by: <name> <<email>>` trailer, repeated at the end of the PR description so a squash
merge keeps it.

## Run-time cost

Steps that spend tokens at run time (searches, file reads, subagents, extra passes) fire only where
needed and stay bounded; anything broader needs the user's explicit request.

generate-lessons leaves its Reading pass and Final check uncapped on purpose: do not add a cap.

A skill that delegates mechanical work to a subagent (a fetch, a format check) says a cheaper model
capable of it is enough when the harness offers one, never naming a model nor requiring the switch.

## Multi-agent quirks

Skills with `disable-model-invocation: true` also need `type: flow`, or Kimi Code hides them even
from manual invocation.

Never put a `:` in a skill description — `: ` in the unquoted value breaks strict YAML parsers
(e.g. Copilot's); avoid the character entirely instead of quoting.

refine-ticket, refine-pr-review, create-implementation-plan and create-manual-test-instructions
say "Invoke manually only" in the description and carry no `disable-model-invocation` flag on
purpose: sibling skills must be able to start them. Do not add the flag.

A skill step that looks for files or folders in a planning directory says hidden and git-ignored
ones are included, since many search tools skip them.

A repo-internal skill in `.agents/skills/` carries `metadata.internal: true`, or `npx skills add`
offers it to everyone who installs the toolkit.

## Next-phase hand-off

A skill that ends by handing work to another skill prints each next-phase option once, as its own
fenced block holding the bare prompt (`/refine-ticket <path>`), never an agent launch command, under
a short label saying what the option is and when to pick it; among alternatives, labels after the
first printed start "or" ("Execute the plan:", then "or split it into tasks first, for small
reviewable increments:"), while a further step rather than an alternative keeps a plain label, and
a lone option needs none. One line before the blocks says to run one in a fresh session or after
clearing this one (`/clear` only the example). An option naming an optional sibling is printed only
when that skill is available, and its skill says where to look: the agent's skills and plugin dirs,
as manual-only skills are missing from the in-session list.

When the harness has subagents and a next phase needs no decision the user has not taken (a small
mechanical change set, no open question), the skill may lead with one short sentence offering to
run that phase as subagents from the current session, each with a defined brief, a report of its
result (`done`, or one line per item it handled) or `blocked`, and the skill-level `autoaccept`
on; nothing is spawned before the user's yes, and the line before the blocks then starts "Or".

## Markdown

Wrap prose lines at the `max_line_length` in `.editorconfig`. Never break code (fenced blocks or
inline backtick spans — a command stays on one line even past the limit), tables, URLs, links, or
YAML frontmatter values to satisfy it.

## Checks

Before shipping a skill, run `skills/compact-skill-creator/scripts/check-skill.sh <skill-dir>`
(wrap, links, frontmatter, version at HEAD and merge base); any other doc goes through
`skills/compact-docs-writer/scripts/check-doc.sh <file>`. The version line of `check-skill.sh` names
the base ref of the merge-base version, resolved offline in the order the script's header gives;
`base unknown` means set the override, `CHECK_SKILL_BASE`. Both scripts judge a CRLF file as its LF
form. `test/compact-skill-creator/run.sh` is their harness: a behaviour change to either script adds
or extends a fixture there in the same change. So does one to a script of `fresh-eyes-review` with a
case in `test/fresh-eyes-review/run.sh`.

A new harness also gets a step, or a "Not run" notice, in each job of
`.github/workflows/harnesses.yml`, and its triggers in `.github/scripts/select-checks.sh`: on a PR,
a check runs only when a changed file matches one of its triggers. A harness that starts to use
another file gets that file as a trigger in the same change.

CI lints every `*.sh` with `shellcheck -S warning`; a deliberate finding gets a
`# shellcheck disable=<code>` line above it.

`/cheap-model-test <name>` tests a skill or rule on a cheaper model and reports where it fails
([CHEAP-MODEL-TEST.md](../test/cheap-model-test/CHEAP-MODEL-TEST.md)); running it after an edit is
optional and costs tokens.

## Install scripts

An option whose value is stored in a file rejects it before storing when it is empty, starts with
`-`, or the file's line format cannot hold it (a newline, a leading `#`).

A behaviour change to `install.sh`, `install-opinionated-rules.sh` or `lib/*.sh` adds or extends a
case in `test/auto-update/run.sh` in the same change; one to what they link or copy on Windows, in
`test/install-windows/run.sh`, which runs only in Git Bash.

## Keeping the docs in sync

When changing skills, rules, manifests, install behavior, or repository conventions, update the
docs in the same change — `README.md`, `AGENTS.md`, `docs/`, and any affected artifact
documentation — so a fresh agent session understands the current behavior without prior
conversation context. Keep `README.md` lean: catalogs and quick-install commands only; detailed
guides belong in `docs/`.
