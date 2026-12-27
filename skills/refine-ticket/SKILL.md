---
name: refine-ticket
description: Refine a development ticket — or brainstorm a raw idea — into a validated, self-contained REQUIREMENTS document — the "what", verified against the codebase. Invoke manually only.
license: MIT
metadata:
  version: "1.32"
---

# Refine ticket

The **Refine** phase: turn a raw ticket — or an idea to brainstorm — into a validated requirements
document a fresh session can plan from. Analysis only — it defines **what** must be true when the
work is done, never **how** to build it, and never touches code.

An idea is a ticket that doesn't exist yet: treat the user's words as the ticket text, and grill
to shape the idea itself — goal, in vs out of scope — before closing the branches that block
implementation.

## Input

A `.TICKET.md` path, a ticket URL or bare id, or an idea in words. When the harness has subagents
and fetch-ticket is available (`../fetch-ticket/SKILL.md` beside this skill), a URL or id is
fetched first by a subagent per fetch-ticket's [delegate.md](../fetch-ticket/delegate.md) — one
ticket per run; several → point at a fetch session instead, which handles sets. A non-empty warn
list stops for one question: supply the files now (`/attach-to-ticket` when available; answered
by running it → resume with the supplied files once it reports) or refine without them. The
fetched file is then the local ticket file. No subagents, or fetch-ticket not available → read
the ticket from its tracker and refine with no local ticket file.

Every lookup in the planning directory, here and below, includes its hidden and git-ignored files.

A local `<base>.TICKET.md` or `<base>.REQUIREMENTS.md` as input: the ticket may have been fetched
again since, beside its file or in a sibling `<base>-vN/` directory. So first search the whole
planning directory, never only the file's own, for `**/<base>*.TICKET.md` (`<base>` without any
`-vN`; one with no `.TICKET.md` under the shorter name, bare or with another `-vN`, is the slug's
own and stays), keeping only `<base>.TICKET.md` and `<base>-vN.TICKET.md`: the highest `-vN` is the
ticket file, and replaces an older one given as input — say so.

An existing `.REQUIREMENTS.md` (a re-run, e.g. once a blocking answer is in): read it and that
ticket file first — none for a tracker ticket → re-read it there, asking for its URL or id when the
file doesn't name it; grill only on what changed since, and update it in place.

## What, not how — but verified against the code

You cannot define the "what" in a vacuum. Every requirement must be checked against the **actual
code, config, and design** — a ticket may be stale, ambiguous, contradicted by the codebase, or
depend on upstream work that isn't implemented yet (e.g. a prerequisite ticket still open). Reading
the code here is for *validating* requirements, not for designing the solution.

The actual code is the base the work starts from, per repo: a branch named by the user, the
project's docs or the ticket, or one holding unmerged work the ticket depends on (in doubt, ask
first), else the default branch (of the `upstream` remote when one exists, else `origin`). Fetch
it and read at that ref (`git show <ref>:<path>`, `git grep -n --full-name <pattern> <ref> -- :/`)
wherever the working tree differs from it; no remote, or a failed fetch → the ref as it stands
locally. Local-only work the ticket depends on (unpushed, uncommitted) is read as it stands.

## Golden rule: never guess — ask

- Anything determinable by reading the code, resolve by reading the code — never ask the user about
  it.
- Anything *not* determinable from ticket + code, ask — never fill the gap with a plausible
  assumption.
- Local environment state (config files, DB contents, env vars) describes only the machine it's on
  — never assume it matches the environment where the reported behaviour occurred; ask the user to
  confirm such values.
- Treat "this probably works like X" as a question, not a fact. Keep "I confirmed X", "the ticket
  claims X", and "I assume X" distinct; the latter two never become the first without evidence. A
  decision marked settled by a ticket or design carries the quote that settles it; no quote, still
  open.
- Before declaring something missing, unique or unhandled ("no X does Y", "X's only user", "the
  existing ones don't cover Z"), search every repo the feature spans for the concept — "not found
  under the name the ticket used" is not "not present".
- Verify both sides of an integration: if a requirement relies on another layer behaving a certain
  way, open that layer and confirm it. Whatever consumes what the ticket delivers (a dependent
  ticket, a second build tool, a client) is such a layer: confirm it accepts every value the
  requirements fix (a language standard, a format, where a value is defined).

## Reconcile against the design when one is referenced

When a ticket points at a design (mockup, screenshot, prototype, design-tool link), that design is
part of the spec. Visual decisions made without seeing it lock in wrong defaults.

- If you cannot actually see the referenced design, ask for it before proceeding. A link you can't
  render is not a design you've read. Prefer a copy already saved with the ticket over re-fetching.
- Once you can see it, treat visual specifics as contract-level: currency, date, and number
  formatting, empty and error states, label wording, spacing, alignment, iconography. The default
  for "is this in the design?" is match the design, not do the minimum.
- Any visual choice you'd otherwise make blind is an Open question, never silently defaulted.

## Read relevant related tickets — context, not scope

When the ticket references others that matter to it (BE/FE counterparts, dependencies, follow-ups),
or others build on it, read them too — they complete the picture and sharpen how this ticket's
requirements are meant. A ticket seldom names its dependents: search the tracker once for others
citing this ticket's id. No tool can search it, or nothing relevant turns up → move on; a hit whose
reliance on this ticket stays unclear once read (e.g. that part still TBD) is a grill question. A
`## Ticket set` section in the ticket file lists locally fetched siblings: read every linked
`.TICKET.md` before grilling; for tracker-only references, judge relevance before fetching, then
fetch one the way Input does. What a sibling supplies — execution order, contracts it owns,
superseded-spec notes — is context only, never requirements: scope stays this ticket's, and
anything a sibling suggests changing is a question for the user, never a silent scope change.

A related ticket's own `.REQUIREMENTS.md` or `.PLAN.md`, finished or not (beside its ticket file,
or under its id among the planning documents), may claim work this ticket asks for too: read each
before grilling, and just before writing any that changed or appeared since, as another session
may be refining it meanwhile. Each deliverable both claim is a grill question on who builds it;
one this ticket gives up is an Override naming the ticket that builds it, and a change the other
ticket's file then needs is drafted for the user in the closing message, never written. None found
or reachable → nothing more to check.

## A prior ticket review is leads, never facts

Unless one was passed in, look for a `.TICKET-REVIEW.md` next to the ticket or an earlier fetch of
it, or in its set directory, preferring the highest `-vN` of the ticket's `<base>` — an earlier
session's triage; say which one you use, or that none exists. Challenge and re-verify everything
in it before relying on it (its citations make that cheap). Its shipped questions are blocking
items: grill first whether the owner answered. The defaults it assumed for dropped cheap details
are decisions to close here — grilled or recorded as Open questions, never adopted silently.
Handoffs are out-of-scope dependencies; verdict and walkthrough are context only. The ticket file
and the code always win; a review older than the ticket file has likely been overtaken — say so.

## Existing requirements

Before the first grill question, look for this ticket's requirements: the `.REQUIREMENTS.md` at
the target path (Location below) or, for a ticket with `-vN` versions and none under its own base,
the highest earlier version's (down to the unsuffixed base). A tracker ticket with no local file
has its slug and target path confirmed before the first grill question, so the check runs there;
an idea in words has them confirmed once its goal and scope are shaped, before the branch
grilling, and the check runs then, at that path only. Found and not the input → say so, name the
`.PLAN`/`.MANUAL-TEST` of that base that would go stale, and, unless the invocation settles it, ask
once:

- **Update in place** (recommended): read that file and the highest `-vN` ticket first, grill only
  on what changed, keep settled decisions, update the same file.
- **Start over**: same base → replace it at write time; an earlier version → fresh requirements
  under this ticket's base, old file untouched.

Never a `-vN` REQUIREMENTS copy beside a ticket of another base; never asked again at write time.

## Grill to resolve every branch

After gathering and code-verifying, **grill** the user — interview relentlessly, never guessing
what they could clarify — to close every remaining decision:

- One question at a time, each with your recommended answer and its reason, worded so that "yes"
  accepts it, via `explain-in-simple-language` when available.
- Facts are yours to find (codebase, docs, tool output, what the user's own edits show): look them
  up, never ask. Decisions are the user's. Never bundle a code-answerable sub-question into a
  grill: "Which name, type, shape, or pattern fits?" is code-answerable — match the closest
  existing analogue, and let that verified convention outrank the ticket's contrary suggestion.
  Grill only on what genuinely remains (product intent, cross-task timing).
- Walk each branch of the decision tree, resolving dependencies between decisions, until there is
  shared understanding and no open branch that blocks implementation.

Separate two kinds of uncertainty:
- **Blocking** — implementation can't proceed without it (a contradiction, a missing referenced
  file). Resolve during grilling, before writing the file.
- **Non-blocking** — a reasonable default exists but a human should confirm. Record under Open
  questions with your tentative answer.

A blocking question only someone else can answer: write the file anyway, with the question under
Open questions marked **blocking**, naming who answers it and the question drafted ready to send
(via `use-conversational-language` when available). Print no hand-off commands while a blocking
entry exists, only the one for once the answer is in: `/refine-ticket <path>.REQUIREMENTS.md`.

## Bug tickets

A ticket is a bug when its tracker type says so (a fetched file's `**Type**` header line, else the
tracker's type field); with no type (an idea, pasted text, a typeless tracker), when its text
reports existing behaviour breaking what should already work, not a wish to change what works as
intended. A non-bug type whose text reads like a bug, or a case neither settles, is a grill
question.

For a bug, try to reproduce it with what the project already provides (running the app, an
existing command or test), the smallest that shows it: a unit test before an integration test
before e2e or the running app, a larger one only when the bug lies in how parts connect. No
scratch script, no source edit, no tracked file written. A run's side outputs (build output,
caches, coverage, reports, snapshots) may land only in scratch space or git-ignored paths; a run
that would write elsewhere is not made, and the bug counts as not reproduced. A run acting on
shared or external state (a remote service, a shared database) is a grill question, never made
unasked. A run exercises the checkout: where that differs from the base, the Reproduction part
names the commit and any uncommitted changes it ran on, and a result the base's code contradicts
is a grill question.

Not reproduced (the attempt didn't show it, or nothing in the project can try it, e.g. a
production-only or external-integration bug) is a grill question on where it occurred
(environment, data, version), per the Golden rule's local-environment line; never assume it fixed
or invalid. Still unreproduced after grilling → the Reproduction part says so and why; that alone
is not blocking.

## "Already exists" / "reuse X" is a directive

When the ticket says a capability exists or names something to reuse, find what's *behind* it (the
service method, query, SP it calls) and anchor the requirement on the smallest extension — relax a
parameter, widen a filter, lift a guard. "Not an exact match" doesn't license a net-new build:
reuse-vs-build-new is a **blocking** question for the user, never a silent default.

## Output: the REQUIREMENTS file

Must stand alone for a **fresh session** with no memory of this conversation and no access to the
ticket — this is the single most important constraint. No "as discussed", "we agreed", or "see
ticket".

Location:
- If the ticket input is a **local file**, write the REQUIREMENTS file in the **same directory**,
  replacing `.TICKET` with `.REQUIREMENTS` (e.g. `FOO.TICKET.md` → `FOO.REQUIREMENTS.md`); if the
  input doesn't follow that convention, append `.REQUIREMENTS` before `.md`.
- If there is **no local ticket file** (a tracker URL/ID read without a fetch, pasted text),
  follow the project's/user's convention for where planning documents live (default:
  `.agents/plans/`). Propose a kebab-case `<slug>` (prefix the tracker id when the ticket is bound
  to one) and the target path, **confirm both with the user** (timing under Existing
  requirements), then write `<slug>/<slug>.REQUIREMENTS.md` there.
- A REQUIREMENTS input is its own target. An existing target is updated or replaced as settled
  under Existing requirements — never asked again here.

Six parts (Verified codebase facts, Overrides, and Open questions may be empty — don't pad):

1. **Context** — 1–3 sentences: the feature, what's in scope, what's out. When the work is only
   a slice of a larger feature, link the big-picture reference (parent story, final-goal/context
   note, design) so the planner sees how it fits; a self-contained task needs none.
2. **Verified codebase facts** — the facts confirmed while validating requirements, recorded so
   the planner builds on them instead of rediscovering: where the relevant code lives, data
   shapes, existing analogues, integration points. Byproduct only — never explore beyond what
   refinement itself needs — and only facts a fresh session would need a search to rediscover.
   Anchor to paths and identifiers; line numbers are hints — they drift. *What is true today*,
   never *how to change it*. When non-empty, open with one line pinning, per repo, the ref and
   commit read (short hash, noting any uncommitted changes read, or a failed fetch) and absolute
   date, warning that the code may have changed since and specifics need re-verifying, and that a
   checkout lacking that commit is behind these facts and needs updating first, unless the ref was
   merged or rewritten since. A re-run re-checks the facts it keeps before moving their pin
   (`git diff <old>..<new> -- <cited paths>`, run from the folder they are relative to).
3. **Requirements** — deduplicated functional + technical list. Tag each item with its source in
   the input: a ticket field (`(Description)`, `(AC)`, `(Comment)`), the user's idea statement
   (`(Idea)`), a grilling answer (`(Grilling)`), a review comment by its opening words and
   `path:line` (`("Validate both new option arguments", install.sh:88)`) — never an answers-sheet
   row number. Group by area when it aids reading. Cite the concrete file path / identifier inline
   wherever a requirement touches code; cite a reused pattern as `path:line-range`.
4. **Overrides** — every deviation from the ticket in what must be true when the work is done: a
   ticket statement changed or dropped, a requirement added. Rewording and merged duplicates are not
   deviations; for an idea, only changing or dropping one of the user's own statements is one —
   requirements shaped while grilling are not. Each entry: what the ticket says or omits, the
   resulting requirement, and the reason with its source — what the code/AC shows, or the user's
   decision while grilling.
5. **Open questions** — non-blocking ambiguities, each with your tentative answer and why it's
   non-blocking. A blocking question appears here only marked **blocking**: one someone else must
   answer (above).
6. **Acceptance criteria** — flat, verifiable checklist the implementation must satisfy; every
   requirement has one that fails when that requirement is broken, never only one that passes
   either way (a green build cited for the version it must pin). A command in a criterion is
   confirmed in the code to run as written and to change nothing where it runs, else the
   criterion says what it changes. A "none left"
   criterion (a removal, a doc sweep) gives its exact search — each removed name as a whole
   word, in every form it is written (case and separator variants) — with an allow-list of
   legitimate hits, and the hits outside that list it finds on the base today: like a
   bug's regression test, it must be seen failing, since a search too narrow passes while stale text
   remains. A search that finds none is widened to the forms the name is actually written in;
   still none, the criterion records that nothing is left to remove.

A bug adds a **Reproduction** part right after Context: the steps, what they show now (observed),
what they should show (expected), and whether you reproduced it and how, or why not.

Each requirement is self-contained; user-facing strings that must stay in a given language are
quoted verbatim.

Done when the six parts, plus Reproduction for a bug, are present and
`grep -niE "as discussed|we agreed|see ticket|as mentioned"` on the file returns nothing.

## Boundaries

- Do **not** write an implementation plan or describe "how".
- Do **not** modify any source files. The only files written, a reproduction run's side outputs
  aside (Bug tickets), are the REQUIREMENTS document, what a delegated fetch-ticket writes, and
  what an `/attach-to-ticket` run in answer to the attachments question writes.
- Beyond the target path and existing-requirements questions above, no need to ask for permission to
  write the document.
- Unasked, do **not** write to the tracker or send a drafted question.

When done, state — in **project-relative paths** — that the requirements file is ready, then hand
off each next phase as its own fenced block under the label quoted below, holding the bare prompt,
after one line saying to run one in a fresh session or after clearing this one (`/clear` is only the
example); a block only when its skill is available (look in the agent's skills and plugin dirs, as
manual-only skills are missing from the in-session list):

"Harden the requirements first, so a fresh reviewer challenges them before planning:"

```
/harden-artifact <path>.REQUIREMENTS.md
```

"Plan the implementation:" (starting "or" when the harden block precedes it)

```
/create-implementation-plan <path>.REQUIREMENTS.md
```

"Write the QA manual test:"

```
/create-manual-test-instructions <path>.REQUIREMENTS.md
```
