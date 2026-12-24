---
name: verify-understanding
description: Verify the engineer is ready to implement a feature through a teach-back conversation over its ticket review.
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "1.7"
---

# Verify understanding

One goal, nothing more, nothing less: verify the engineer is ready to move to the implementation
phase. Exercise their understanding of a feature before they work on it — the pipeline's other
artifacts serve fresh agent sessions; this step serves the human. Active recall: the user produces
the feature in their own words, you only steer and fix. Re-runnable: right after the ticket
review, or days later just before implementation — every run starts fresh from the review file, no
state kept between runs.

## Input

A `.TICKET-REVIEW.md`. Read it and the ticket files and parent it links. A reference that exists
only as a tracker URL (no local file) may be read from the tracker at conversation time.

For each ticket the review read, search the whole planning directory (`**/<id>-*`, hidden and
git-ignored files included), not only the ticket's own: a newer `-vN` re-fetch lies flat beside the
file or in a sibling `-vN/` directory. One with that ticket's `Source` has likely overtaken the
review: say so, read the newest ticket files, and treat the review's open questions as possibly
answered there. Then look for a `.TICKET-REVIEW.md` under the newest ticket file's base, flat beside
it or inside its `-vN/` directory: one that exists and is not the input → say so and run the
conversation from it for the tickets it covers, the given review at most context there; none → go on
with the given one. The `.REQUIREMENTS.md` of the newest ticket file's base (none: the ticket's
latest across `-vN` versions) is read for its Overrides, which win over the ticket text.
Given a ticket (file, URL or id) and no review, never improvise one: say a review is needed and
stop, handing off `/review-ticket <ticket-file>` (no file on disk → the URL or id given; format at
the close) when review-ticket is available (look in the agent's skills and plugin dirs, as
manual-only skills are missing from the in-session list); not found there → name the skill, print no
command.

## The conversation

A conversation, not a test — the last sync between a dev and their PO before development starts.
Word your probes and corrections via `explain-in-simple-language` when available.

1. Ask the user to explain the feature in their own words: who uses it, what they see and do, why
   the feature exists, and what each ticket contributes.
2. Let them produce the narrative. Probe one weak spot at a time; correct and complete only from
   the review file and the referenced materials — flag what those don't settle, never improvise
   requirements.
3. Stay at that PO–dev depth: journey, actors, purpose, per-ticket contribution — not DTO,
   field, or architecture detail.

When the product's user-facing language differs from the conversation's, name each page, text, or
element with its user-facing term in parentheses — "the client area (klantportaal)".

Done when the user has correctly produced the journey, why the feature exists, and every input
ticket's contribution — a part you corrected or supplied counts once they have said it back in their
own words — enough to start implementing; or when they want to stop. Close with a short wrap-up
naming anything missing or still shaky, then, only when refine-ticket is available, hand off
refining each ticket, in the set's suggested execution order, as its own fenced block under a label
naming the ticket, holding `/refine-ticket <ticket-file>`, after one line saying to run one in a
fresh session or after clearing this one (`/clear` is only the example). A ticket whose newest
version has a `.REQUIREMENTS.md` is already refined: say so, no block, unless the requirements owner
has answered a question still open in that file → `/refine-ticket <requirements-file>`.

## Boundaries

- The conversation is the product: write no files.
- Read-only on the tracker.
