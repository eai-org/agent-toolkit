---
name: compact-docs-writer
description: Draft, rewrite, or refine a doc for maximum token economy without losing any rule or intent. Use for docs kept in version control and regularly re-read by agents; skip throwaway docs like plans.
allowed-tools: Read, Write, Edit, Glob, Grep, Bash
license: MIT
metadata:
  version: "1.17"
---

# Compact docs writer

Rewrite a doc — or draft a new one — for **token economy**: carry **all** its rules and intent in
the **least text possible**, because the doc loads into agent context and is paid for on every
read. Then prove nothing was lost: present the change with a word delta measured from the files,
and apply only on approval.

## Core principle

Write each piece of information with the least text that still preserves every rule, constraint,
edge case, and intent. Two directions, equally binding:

- Cut duplication, filler, and anything restatable more briefly.
- **Never** drop text whose removal loses information or instruction, just to be shorter.

Recurring reflex: *"Can this exact rule be said in fewer words?"* — if yes, do it.

The **no-op test** licenses one more deletion. Ask of each sentence, in isolation: *"does it
change the agent's behaviour versus its default?"* If not, it's a no-op — the agent already acts
this way, so removing it loses nothing: delete the whole sentence rather than trimming words from
it. A rule added because an agent got it wrong is not one: that default has already failed.

**Worth its cost.** Every read pays for added text, and each new rule brings cases of its own. So a
rule for a very rare case is usually not worth adding, however short: weigh how often the case comes
up, and how much harm it does, against what the text costs. The presentation names each rule left
out for this; what the user or agreed requirements asked for is never left out.

**Durable only.** No state that changes as work moves on (status, progress, a decision's date,
current counts, "so far" lists) outside a doc that exists to record it (a decision record, a
changelog, a progress log), and no unrequested rule or name for a case that has not come up: a draft
adds none and writes a decision as the rule it sets; state already in the doc is proposed for a move
to where the project keeps state. ("Auth: `src/auth/`", not "Auth: `src/auth/` (12 files; reviewed
in full on 3 Mar)".)

**Firmness fits the rule.** A rule taken from the user's words or correction is as firm as they
were. An existing rule, one moved from another doc included, keeps its firmness unless the user's
words or correction change it; where it misfits, propose the change in the presentation instead of
drafting it. Any other gets strict words ("never", "always", "must") where breaking it does real
harm, a plain instruction ("bump the version") where it is simply required, and soft words ("prefer
X", "no need to ask") only for a preference or a permission. Strict everywhere hides the rules that
matter; soft everywhere gets them skipped.

Compaction counts words and information density, not whitespace. Blank lines between distinct chunks
cost effectively nothing and aid the human reader, so keep them where they help; never collapse a
long passage into one dense block to look shorter. The same economy runs both ways: a
human-readability gain that is free or near-free in tokens — a blank line, a line break, a
semicolon-chained enumeration rendered as a bullet list — is always applied, never skipped to look
compact.

Structure follows the same economy: **co-locate** a concept — its rule, exceptions, and caveats
under one heading, never scattered — so a reader who jumps to one part gets the others with it.

An **example pair** (good vs bad, before vs after) differs only in the point it teaches: any other
difference reads as part of the rule. Check that the good side breaks neither that rule nor those
next to it.

## Leading words

When one concept keeps getting restated, collapse it into a single **leading word** the model
already carries from pretraining, and reuse that word wherever the concept applies: it anchors the
same behaviour in one token and reads sharper than any paraphrase. The collapse still obeys the
core principle — the word must carry every constraint it replaces, and whatever it doesn't carry
stays spelled out: "fast, low-overhead feedback" collapses into a *tight* loop, but a
"deterministic" requirement isn't inside *tight*, so it survives as its own word. Hunt for these
collapses in every pass.

## Workflow

1. **Compact.** Rewrite the target to meet the core principle in one pass — a first draft already
   meets the standard; don't ship a loose draft expecting a later pass to tighten it. If a chunk is
   needed only in a sub-case and is big enough to tax every read, you *may* suggest extracting it
   into a referenced file — never force it; the enforced standard is compact text, not splitting.
2. **Self-review** before presenting (terse yes/no):
   - Every original rule, instruction, edge case, and intent still present?
   - Every surviving rule in the fewest words — tight phrasing, not just free of redundancy?
     Answer by drafting a shorter rival phrasing for each new or rewritten sentence, not by
     re-reading: an unchallenged yes is a rubber stamp.
   - Removal audit against the **rendered diff, not memory**: read every removed line — and every
     reordered or merged one, which count as removals — and confirm each drops only duplication,
     filler, or a verified no-op, never a load-bearing rule, instruction, edge case, or nuance.
     After a merge, re-verify the result still carries every item from both sources.
   - Rule removed or weakened, duplicates aside? Find why it was added, in the message of the commit
     that added it: `git log -S'<words from one line>' -- <file>`, followed back through rewraps and
     rewordings, and without `-- <file>` through renames and moves (`git blame` shows only the last
     change), until searching on would cost more than the cut saves. Unless the user asked for that
     change, keep the rule, offering its removal in the presentation when its reason no longer holds
     or none is found. A no-op still goes. A new rule that prevents a case does not replace the one
     for when it happens anyway. The presentation gives the reason behind each rule that goes, or
     says that none was found.
   - Compacted a whole doc, and an existing rule is too soft for the harm it prevents? The
     presentation proposes the change.
   - Addition audit against the same rendered diff: every added sentence must pass the no-op
     test and, unless it only rewords or moves an existing rule, be **Worth its cost** — cut any
     that fail — and follow **Firmness fits the rule**; a ban on what the agent may add on its own
     says it never drops what the user or agreed requirements asked for.
   - Changed a passage's meaning, not only its wording, renamed a term or heading, removed or
     renamed a file, or changed how one caller runs a shared script or check (a new mode, flag or
     argument)? Search the target's repo, hidden folders included, for one distinctive phrase of
     each such passage's old wording, each form of the old name (case, separator, singular/plural,
     `&`/`and`, anchor slug), the file's old path and name as docs link it, or the script's name;
     each copy or citation (inline in another doc, or a companion rule), each doc linking the file,
     and each other caller with the same gap, takes the same change in the same diff and joins the
     draft set, under its own doc's conventions, except where that contradicts its doc's rules,
     which the presentation names.
   - Draft set holds a file of a skill with a version? Then that version's bump too, unless an
     unmerged change already set it.
   - [scripts/check-doc.sh](scripts/check-doc.sh) passes on each draft, those that search added
     included, run with `CHECK_DOC_AS=<its target path>` while it sits in scratch? Wrap and link
     conventions a script can hold; fix every failure. Links then resolve in the working tree too,
     so when the draft set adds, removes or renames a file, add `CHECK_DOC_DRAFT_LINKS=1` and lay
     the drafts out in a scratch tree with every unchanged file or folder their links reach, at
     repo-relative paths, never a removed file or a renamed file's old path.
   - Restructured files an agent navigates by (an entry file and the docs it links)? When the
     harness has subagents, offer a fresh-reader test in the presentation: read-only subagents on
     a cheaper model answer realistic task questions from the docs alone ("you must add X: what do
     you read first, where does it go?"), starting at the drafted entry file in a scratch tree of
     the drafts and every unchanged doc their links reach, at repo-relative paths; each miss goes
     back into the draft.
3. **Present & confirm.** Show the change as a unified diff inside a fenced `diff` code block, its
   fence longer than any fence inside it — every removed line prefixed `-`, every added line `+`, so
   they render red/green — and when a long line changes by only a few words, add a word-level view
   (`[-removed-]{+added+}`) pinpointing them. Include a word/token delta **measured from the files,
   never estimated**: write the not-yet-applied draft to a scratch file (in the session's
   temp/scratch dir, never the working tree) and `wc -w` it against the original. Label it not yet
   applied and awaiting approval; apply only on approval; after applying, say so plainly. Ask for
   approval in the presentation text or in a later turn, never via a question tool call in the same
   turn: text emitted before a tool call may not be displayed, so the question would land without
   the draft.
