---
name: self-improve
description: Capture durable user feedback into the governing skill, doc or check, or a new one when none fits, so future sessions don't repeat the mistake. Use when the user rejects, reverts, or overrides the agent's output or approach on something a skill, doc or check covers or should cover, and when manually invoked to improve or create guidance.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash
license: MIT
metadata:
  version: "1.23"
---

# Self-improve

**Suggest** durable improvements to the skill, doc or check that should have steered the agent,
so the next session gets it right without being told again — and apply them only after the user
approves. The skill proposes; the user stays in control of every change. Three ways in:

- **Manual** — the user invokes `/self-improve` to deliberately improve a skill or doc.
- **Self-triggered** — the agent notices it was corrected on something a skill, doc or check
  governs (or should). Don't silently correct and move on, but don't derail the task either: note
  each lesson, finish what the user asked for, and offer to persist them once, as one list, when
  that task is done and the corrections have stopped; an offer left unanswered is not repeated.
- **Driven by another skill** — a caller hands over lessons already phrased as durable guidance
  (directly, through its hand-off prompt pasted by the user, or to a subagent it spawns per
  [delegate.md](delegate.md)), sometimes with all or part of a target it settled with the user
  (scope, form, path — possibly a new file or a merge into an existing one) and, when it knows
  it, each lesson's origin (step 2). Skip step 1; skip step 2 for a lesson whose target the caller
  settled fully, run it for the rest keeping what the caller settled — its canonical-source check
  (settled path included), Mechanical lesson and Wire the origin bullets, new-doc indexing
  requirement and naming of each skill/doc left out always apply. Several lessons at once → first
  propose their placement as one table, each lesson with its doc, existing or new; then draft +
  apply, lessons sharing a target as one diff.

"Skill/doc" means any standing instruction: a `SKILL.md`, `AGENTS.md`/`CLAUDE.md`, a
coding-standards or convention doc, a rules file — anything that guides future agents. A "check"
(lint rule, hook, CI job) enforces one mechanically and is not a skill/doc.

## Hard rules

- **Confirm before applying.** The skill's job is to **suggest**, never to change text on its own.
  Never edit a skill, doc or check without the user's explicit go-ahead on the concrete change —
  present it as a diff and apply only on approval, whether the user invoked the skill or the agent
  self-triggered — except under Autoaccept, below. State plainly whether a change is not yet
  applied (awaiting approval) or already applied (and where), so the user never has to ask.
- **Editing any skill/doc → always route the write through one of two skills to keep it compact;
  never edit it directly.** A `SKILL.md` goes through
  [compact-skill-creator](../compact-skill-creator/SKILL.md); any other doc (rule,
  `AGENTS.md`/`CLAUDE.md`, convention doc) goes through
  [compact-docs-writer](../compact-docs-writer/SKILL.md). Actually invoke the skill and follow its
  workflow *before* drafting or applying; reading it, applying its principles by hand, or naming it
  after a direct edit does not count. Only where there is no skill tool or the call fails for a
  technical reason, read that `SKILL.md` instead and follow the whole workflow, checks included;
  each skill it invokes gets its own call under this same rule. A call the user or their permission
  settings refuse (decline, cancel, deny rule, automatic denial) gets no fallback: leave its file
  unedited and put it to the user. A check is edited directly.

## Autoaccept

The word `autoaccept`, in the invocation or a caller's brief, is the go-ahead given in advance:
each lesson's target (the placement table included) and edit take the agent's own recommendation
and are applied without the diff being confirmed (the compaction skills' present-and-confirm step
included), each reported with the file it changed or that already covers it. Still put to the user
(in a subagent, reported `blocked`), unless they already answered that question: a lesson that
reverses an existing rule, one needing a new target or an ask on its canonical source (step 2), one
whose compaction call was refused, and any placement the agent is unsure of.

## Recognize a persistable correction (self-trigger)

Signals the agent was corrected in a way worth persisting: the user rejects or reverts a choice
("no, do X instead"), states a standing preference ("we always…", "never…"), or redirects an action
the agent took under a skill or doc.

**Only persist a *durable* lesson** — one that generalizes and will recur. Skip one-off,
task-specific tweaks that won't apply next time; persisting those pollutes the docs. The same
correction the user made separately in two places or sessions is durable, not a local choice; one
change spanning several spots (a rename in a declaration and its callers) counts once. Whenever
unsure whether it generalizes, ask the user.

## Workflow

1. **Capture the lesson.** State, in one line, the general rule the feedback implies — not the
   surface incident ("Mock external HTTP in unit tests," not "the agent mocked the wrong call").
   A reason the user did not state is inferred from what they changed and kept, marked inferred,
   and confirmed through the proposal, not asked first. Test the wording: it covers other forms of
   the same slip (a count → also an ordinal, a numbered file name), states the action that
   prevents it and not only its subject, keeps a procedure's how (command, format, script), would
   not be wrong if copied into the output it governs, and is as firm as the user's words ("never"
   or "always" only where they said it, "consider" where they did; "fine where X" never
   becomes "only where X").
2. **Locate the target.** Settle scope first: would the lesson hold in another project, whatever
   caused the slip in this one? No → a project doc, rule or wrapper, never a shared generic skill.
   Yes → the governing skill or doc, shared ones included. Any file the proposal changes or creates
   that is, or sits in, a symlinked or synced copy (shown by a link on it or a parent folder, or by
   a lock file, sync script or installed plugin folder of its repo or install folder that covers it)
   is edited at the canonical source that link or marker leads to, never one searched for — the
   proposal says so; source unclear, out of reach or shared beyond the lesson's scope → ask,
   recommending a home the user controls that no update overwrites. Find each skill/doc that governs
   this action, one the faulty output was written or reviewed under included (search skills,
   `AGENTS.md`/`CLAUDE.md`, convention docs), and name each one left out, with why, where the user
   first sees the target; when the repo defines a doc-placement guide (e.g.
   `.agents/docs/README.md`), follow it for locating and creating targets. If any exists, the target
   is among them: the most general one that owns the lesson's concern (a rule on how any text reads
   goes to the clear-writing skill, not to the task skill whose output broke it), since a task's
   skill or doc holds only what is specific to its task. If the lesson's rule already existed yet
   failed to steer the agent, the discoverability gap *is* the lesson, not a no-op: don't stop at
   "the rule exists." Diagnose why
   it didn't fire (buried, in a doc the agent wouldn't open for this action, scoped or worded too
   narrowly, or unenforced) and fix that root cause: surface it where the agent looks, widen its
   scope, cross-reference it, or enforce it mechanically. If none fits, propose a new target and ask
   before drafting: a check for a mechanical lesson (below), a new skill for a recurring workflow, a
   new rule for a standing constraint, or the most fitting doc otherwise; a new doc comes with its
   entry-file index line and read-when hook, or nothing ever loads it. Ask whenever unsure.
   - **Mechanical lesson** (a banned API, an import shape, a file location: any fixed pattern) →
     propose a deterministic check over prose; the check is declined, or no tooling can host it
     (the proposal says so) → write the rule. Read the repo's check scripts and CI first: wire or
     repair an existing check rather than add one.
   - **Wire the origin** — the skill or doc the faulty output was written under — in the same
     proposal, when a skill/doc target is out of context while it runs:
     - an entry file gets a read-when hook to the target;
     - another origin no broader in scope than the target gets an instruction to load it (invoke
       the skill, read the doc), never a bare mention;
     - a broader one, or a skill whose target is an opt-in rule, gets nothing.

     Each skill/doc found above that loads the target wherever its copy of the lesson's rule
     applies loses that copy, except a fallback for when the target is absent. Origin not named by
     the caller, seen in this session nor shown by the lesson → no reference, never a guessed one,
     and the closing message says so.
   - **Place by context cost.** Always-loaded docs (`AGENTS.md`/`CLAUDE.md`) hold mostly pointers;
     a rule that matters only when reviewing goes in a review-time doc, not implementation context.
3. **Draft the edit.** Write the rule into the target as the least text that fully captures it:
   agent-agnostic ("the agent", never a vendor name), any example in a shared target generic, never
   from the project the lesson came from, no process narration, no restating — a real durable
   instruction. Prefer tightening an existing rule, or widening its subject so the case falls
   under it but no further than the lesson holds, over appending a sub-case, and a sub-case over
   a new rule. Edit only what the lesson governs: a cause the agent only suspects is named in the
   closing message, unedited; a lesson on human-read text goes into its target like any other, but
   agent-read text is reworded to obey it only at no token cost; step 4's compaction skill runs on
   this edit alone, never its whole doc. If the lesson **reverses** an existing rule,
   surface that explicitly — show the old rule, the feedback, and the proposed replacement — and
   never overwrite it silently; the contradiction may mean the feedback is context-specific, not a
   true reversal. A check is drafted outside the repo, with its proof: run it on a reproduction of
   the mistake (must fail) and on the corrected case (must pass), both results in the proposal; one
   that cannot run here is labelled untested.
4. **Apply the edit.** Route the write per the Hard rules — `SKILL.md` → compact-skill-creator, any
   other doc → compact-docs-writer, a check → edited directly (a versioned skill's doc or check
   adding that skill's `SKILL.md` version bump, through compact-skill-creator, to the same diff,
   both written or neither) — presenting a diff and applying only on approval, Autoaccept aside.
   Done when every handed-over or captured lesson is applied, declined by the user, reported as
   already covered (no file edited for it) or still put to the user (Autoaccept or a refused call),
   each named in the closing message.
