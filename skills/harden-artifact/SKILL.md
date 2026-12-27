---
name: harden-artifact
description: Harden a REQUIREMENTS or PLAN document against its ticket and the code before the next phase picks it up.
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "0.10"
---

# Harden artifact

Make a `.REQUIREMENTS.md` or `.PLAN.md` — the **artifact** — safe to hand to the next phase:
every deviation from its ticket deliberate, explained and correct; every claim true; nothing
blocking the session that picks it up. A fresh-context reviewer hunts, the session challenges
each finding, and only what survives changes the artifact — which **must never end worse than it
started**.

A session that wrote the artifact cannot judge findings on it: say so and propose a fresh session
before continuing.

## Resolve the sources

Every lookup of a ticket or planning document below includes hidden and git-ignored files.

- **Artifact** — the file the invocation names; ambiguous or neither kind → ask. A plan — the
  artifact or one of the same base — with a ticked task is already being built, past where
  hardening belongs → say so and ask before going on.
- **Ticket** — the document the artifact was refined from, found by file name: the artifact's
  suffix replaced by `.TICKET` (`FOO.PLAN.md` → `FOO.TICKET.md`), or, when the stem names another
  source, that file (`FOO.PR-REVIEW.REQUIREMENTS.md` → `FOO.PR-REVIEW.md`). A `.TICKET.md` is
  taken at its latest version: with `<base>` the artifact's base stripped of any trailing `-vN`,
  the highest `-vN` among flat `<base>-vN.TICKET.md` in the artifact's directory and the
  `.TICKET.md` inside the highest `<base>-vN/` directory beside it, whatever that file's own name;
  none → `<base>.TICKET.md`. A choice other than `<base>.TICKET.md` is named before the review.
  A source with decisions recorded beside it (a PR review's `.ANSWERS.md`) is read with them: only
  what they accept (verdict `address`, `partial`, `bot: included` or `bot: partial`) is the
  ticket, a row whose Notes say `kept from round K, row M` excluded whatever its verdict — the
  rest is out of scope, never a deviation, never recorded in the artifact. A row whose Notes say
  `joined from round K` is judged by its verdict like any other, its comment text read from round
  K's PR-REVIEW file (`FOO.PR-REVIEW.md` for K = 1, `FOO.PR-REVIEW-K.md` otherwise).
  Ambiguous → ask; no file → ask whether the ticket lives elsewhere (a tracker id, pasted text)
  before treating it as none.
  None (e.g. requirements brainstormed from an idea) → say so: a plan is compared with its
  upstream alone; with neither, the review runs without the Deviations lens.
- **Upstream** (a plan only) — its name with `.PLAN` replaced by `.REQUIREMENTS`, when that
  exists.
- **Related tickets** — those on disk, searched for in the artifact's whole planning directory,
  never only its own folder: the ticket's `## Ticket set`, its parent, its siblings, later ones that
  build on this work included.
- **Repos** — every repo the feature spans, as named by the ticket, the artifact and the project's
  governing docs: where it is built, the other side of each integration it relies on, and whatever
  will consume what it delivers (a backend ticket's frontend, a library's apps, an API's other
  clients, the readers of a changed table). Any that can't be located → one batched ask for
  their paths, autoaccept or not; the user may skip one.

Done when the artifact, the ticket or its absence, and each repo's path or skip are settled.

## Review

Load and follow [fresh-eyes-review](../fresh-eyes-review/SKILL.md) — inputs all explicit, so it
runs without its confirmation step — with the whole artifact as the changeset, one sentence of
intent (the ticket's title — without a ticket, the artifact's own summary — and the phase the
artifact feeds), the sources above (skipped repos named as unavailable), and this mandate in
place of its default:

- **Deviations.** List every difference between artifact and ticket (for a plan, its upstream
  too) in what must be true when the work is done — dropped, added, changed; rewording and
  merged duplicates are not differences, nor is a plan's "how". Each needs a written reason,
  anywhere in the artifact or its upstream: none → a finding. A reason is itself a claim.
- **Claims.** Every decision and factual statement is a claim to test, never accepted because it
  is written. Probe each source class:
  - code — every repo, both sides of each integration, searching for the concept and never only
    the spot the artifact names;
  - related tickets — on disk first; the tracker, read-only, for a specific doubt;
  - designs the ticket references;
  - other docs in the ticket's directory;
  - branches and PRs the tickets link.
- **Future fit.** Does what the artifact delivers fit whoever builds on it next: a later ticket's
  needs, the way the consumer's code already uses analogous things (names, shapes, errors,
  paging)?
- **Readiness.** A fresh session can act on the artifact without the ticket or any conversation;
  no open question blocks the next phase; acceptance criteria are verifiable. Requirements say
  what, never how. A plan's steps are concrete enough to act on, ordered without broken
  intermediate states, and together cover every acceptance criterion.

Grounded bar: every finding names the document the mistake originates in and a citation
verifiable blind — file path + lines + verbatim quote, ticket id + quoted text, or design frame
id; zero findings is a valid outcome. The reviewer also reports, per source class, what it probed
and what it could not reach — unreachable is unchecked, never skipped silently.

Done when the reviewer has returned its findings — possibly none — and its source coverage.

## Challenge

A finding is a conclusion too: before any edit, try to disprove each one. Open its citation and
confirm it exists as quoted **and proves the point** — related evidence is not proof — then hunt
for what contradicts it: a written reason the reviewer missed, a code path elsewhere. Disproved →
dropped, kept for the summary with why. Each survivor is:

- **proven** — ticket text or code settles both that it is a mistake and what the correct text is;
- **suspected** — everything else: not provable, more than one reasonable fix, or a fix that
  changes what gets built beyond what the ticket states (most Future fit findings). A deviation
  with no written reason is suspected too — it may be a decision nobody recorded — unless the
  artifact contradicts itself on it (a requirement its acceptance criteria miss, a plan missing
  what its upstream requires) or the code proves its text wrong. Always suspected: a finding resting
  on code in a checkout on another task's branch, or in one whose history lacks the commit the
  artifact or its upstream pins, in both cases unless that commit holds the same code; the ask names
  that state.

Done when every finding is dropped, proven or suspected.

## Decide

One finding at a time, recommending a disposition with a one-line why, worded via
`explain-in-simple-language` when available — the user decides:

- **fix** — edit the document the mistake originates in, then the requirements or plan of the same
  base the fix reaches: a plan faithful to requirements that lost an acceptance criterion →
  restore it in the requirements, then align the plan; a requirements fix reaches an existing plan
  of the same base. A plan's `## Tasks` section is never edited: a split plan a fix reached is
  re-split by the Wrap up hand-off, never during the walk.
  A mistake the ticket itself carries is corrected in the documents derived from it, upstream
  first — a ticket file is never edited — and recorded with its reason where each keeps its
  overrides; a deviation the user confirms deliberate gets its reason recorded there too, so no
  later reader re-raises it.
- **dismiss** — record the user's reason for the summary.
- **defer** — handed onward (a question for the requirements owner, a follow-up ticket): record
  the destination in one line for the summary; drafting its text is in scope, posting it is not.

**Autoaccept** — the word `autoaccept`, in the invocation or said during the walk, hands the
remaining decisions of this invocation, later rounds included, to the agent: a proven finding is
fixed without asking; a suspected one is still asked, and the asks before the review and in Wrap up
stand.

Every edit, in any mode:

- rests on cited evidence — a ticket quote, a code location — or the user's explicit decision;
- never changes a decision documented as deliberate on the reviewer's or the session's opinion
  alone — ask;
- in doubt, leaves the text untouched and asks;
- reads as the author's own text, with no trace of the review;
- has its replaced text kept for the summary — planning files are often untracked, so no diff
  will show it.

Done when every surviving finding has a disposition.

## Rounds

Any edit earns a fresh round: a new reviewer on the whole artifact with the same prompt, told
nothing of earlier findings or decisions. A re-raised finding matching a dropped, dismissed or
deferred one keeps that outcome unless it brings evidence the earlier one lacked. Rounds stop when
one leads to no edit, or at 2 per invocation; the user may stop earlier or ask for more. When every
edit of a round only rewords, its meaning kept, offer the fresh round instead of starting it, naming
each reworded edit, even under autoaccept: the user decides, since only a fresh reader can tell
whether new wording reads as meant.

Done when a stop condition has ended the rounds.

## Wrap up

Before printing, write each source left unchecked that a claim of the artifact rests on into the
artifact, as the author's own text with no trace of the review and no round for it, when a
reasonable default exists: in requirements a non-blocking Open questions entry with its tentative
answer; in a plan a note in the How of the step relying on it. Without one it blocks: an ask, the
artifact not ready while it is unanswered.

Print — no review file is written; what a later reader needs lives in the artifact:

- whether the artifact is ready for the next phase, what blocks it if not (a finding deferred
  as a question, an unanswered ask), and whether the review ran same-context (weaker);
- **Fixed** — each with the text before and after, and its evidence;
- **Dropped in challenge**, **Dismissed**, **Deferred** — each with its reason or destination, a
  deferred one also with its drafted text;
- sources left unchecked, with the claims resting on them and the text written for each;
- edits no later round covered;
- other documents derived from an edited one (e.g. manual test instructions, a split plan's
  tasks, the replies in a PR review's `.ANSWERS.md`), as possibly stale.

Fixed findings sharing a cause that a governing skill or doc covers, or should — the skill
that wrote the artifact, a project doc — are a lesson: when `self-improve` is available (look in
the agent's skills and plugin dirs, as manual-only skills are missing from the in-session list),
print it in one line with its target and offer to run it, never unasked. One-off slips earn no
offer.

Ready → hand off the next phase, each option as its own fenced block under the label quoted below,
holding the bare prompt, after one line saying to run one in a fresh session or after clearing this
one (`/clear` is only the example); a block only when its skill is available, looked up like
`self-improve`; requirements with a plan of the same base hand off that plan's next phase in place
of create-plan:

- After requirements — "Plan the implementation:" and "Write the QA manual test:":

  ```
  /create-implementation-plan <path>.REQUIREMENTS.md
  ```

  ```
  /create-manual-test-instructions <path>.REQUIREMENTS.md
  ```

- After an unsplit plan — "Execute the plan:" and "or split it into tasks first, for small
  reviewable increments:"; after a split plan a fix reached, the split block alone, labelled "Split
  the plan into tasks again, replacing the current split:":

  ```
  Execute the plan <path>.PLAN.md, then run the project's validation (lint, tests, build); report, never commit
  ```

  ```
  /split-plan-tasks <path>.PLAN.md
  ```

- After a split plan no fix reached — "Execute the tasks:":

  ```
  /execute-plan-tasks <path>.PLAN.md
  ```

Done when all are printed.

## Boundaries

- Files written, scratch aside: the artifact, plus its upstream requirements or derived plan when
  a fix reaches them — no review file, no source code.
- Read-only on the tracker, the repos and git.
