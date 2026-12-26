---
name: fresh-eyes-review
description: Fresh-eyes review of a changeset by a fresh-context agent — catches what the authoring context reads past.
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "1.8"
---

# Fresh-eyes review

A context that produced a change reads its intent, not its text, so same-context review misses what
a fresh reader would catch. The fix is procedural: a reviewer whose context holds only the
artifacts.

## Workflow

1. **Resolve the inputs.** The changeset: whatever the invocation names — a branch, a commit, a
   diff range, a draft vs its original. Given none, infer it from the session — usually the work
   just finished, committed or not; no VCS required. With no session context to draw on, fall back
   to git: the working tree against HEAD (`git diff HEAD` plus untracked files) and the branch
   against its merge base with the fetched default branch of the `upstream` remote when one exists
   (fork workflow), else of `origin`, else of the branch's tracking remote (`git ls-remote
   --symref <remote> HEAD`). One non-empty → take it; both → offer both in step 2's proposal;
   neither, or no target found → ask what to review.
   Pin the changeset as concretely as the environment allows — a diff or commit range where one
   exists, with the change's untracked files named beside it (no diff shows them), otherwise the
   touched files, with their prior state when reconstructable. Alongside it, a short statement of
   what the change is supposed to achieve, when one exists (the task as stated, a PR or ticket
   description); when this session authored the change, never include the session's own reasoning,
   plan, or messages — leaked rationale recreates the blindness the fresh context exists to
   remove. Strip what the change deliberately leaves for later, whatever its source: naming it
   walls off the omissions lens below. Done when changeset and intent are pinned down and free of
   authoring context.
2. **Confirm the prompt.** Assemble the reviewer prompt — changeset, intent, the exclusions,
   no-write rule, mandate and default return of step 3, and any further reviewer instructions the
   invocation supplies (e.g. what to report back). When the invocation supplied changeset, intent,
   and mandate explicitly (e.g. a driving skill), nothing was inferred, so skip the confirmation
   and proceed. Otherwise show the prompt to the user verbatim and wait for approval; fold any
   doubt about an inferred changeset into the proposal rather than asking separately. Text emitted
   before a tool call may not be displayed, so never show the prompt and then ask via a question
   tool in the same turn — end the turn with the prompt and a plain-text ask, or embed the prompt
   in the question tool. Done when the user has approved the prompt, as shown or amended — or the
   explicit-inputs skip applied.
3. **Spawn one fresh-context reviewer** (a subagent or equivalent isolated session, e.g. a
   non-interactive run of the agent's own CLI with the prompt) with the prompt, free to read any
   surrounding project material — except the paths the prompt lists as excluded: any exclusions
   the invocation supplies, plus, when this session authored the change, session-authored files
   that are not part of it (plans, notes, scratch), since a fresh context cannot tell them apart;
   and, when the change implements a task rather than documents it, whichever session authored it,
   the task's requirements, plan, decisions, handover and earlier reviews that are not part of it,
   unless the invocation has the reviewer read them.
   It writes nothing into the project: every run it makes (tests, probes) disables or redirects to
   scratch space its side outputs (coverage, reports, snapshots), which tooling writes in-tree by
   default. A probe that writes, git writes included, runs only in the scratch folder that the
   session created and names in the prompt, always by its absolute path, and stops when a setup step
   fails: a probe that relies on the current directory then runs in the project. A git probe gets a
   repo of its own there: from `git init` in a new folder, or from
   `git clone --shared -o origin -c remote.origin.pushurl=no-push`, since a push, or damage to a
   hard-linked object file, would reach the project. Before it writes, it checks that
   `git rev-parse --path-format=absolute --show-toplevel --git-common-dir`
   prints that repo's folder (symlinks resolved) and the `.git` inside it: a plain folder can belong
   to a repo above it, and a copy of a linked worktree commits to the real branch. A clone starts on
   the project's branch without its uncommitted changes: switch it to the commit under review, or
   for uncommitted work to the `HEAD` of the checkout that holds it. Only when the change, or what
   it builds on, is uncommitted, bring that over: delete in the clone every path it touches, old
   names and untracked files included, then copy those that exist in that checkout (`cp -pP`, or
   `git checkout-index --prefix=<clone>/` when only staged changes are under review). Unless each
   path is then the same as there, or as in its index for staged changes, the setup failed. Name the
   base by its commit, since the clone's `origin/<branch>` is the project's local branch. Before
   spawning, create a marker file in scratch space and save there, for each repo or directory the
   reviewer may run in and always for the session's own project, the file list
   (`find <dir>/ -type f -not -path '*/.git/*'`) and, in a git repo, the output of
   `git status -sb`, `git rev-parse HEAD`, `git for-each-ref`, `git worktree list` and
   `git config --local --list`; afterwards, a listed file now gone was deleted, an unlisted one
   created, a listed one newer than the marker (`-newer <marker>`) modified, and a changed branch,
   commit, ref, worktree or config is a git write. A changed remote-tracking ref, tag or `behind`
   count may also be a fetch: report it as either, unless `git reflog show <ref>` has a new
   `update by push`. Its mandate, unless the invocation redirects it
   (e.g. security only): regressions and correctness, including contradictions with surrounding
   code, rules, or docs — though matching surrounding code is not correctness: verify any pattern
   the change extends or mirrors is itself sound, since completing a broken rollout inherits its
   breakage; ambiguities a reader without context would trip on; when an intent statement was given,
   whether the change does what it says; overreach — a restriction the change adds or tightens (a
   rule, a validation, a guard) that also blocks harmless cases: name one, and the narrower
   condition that still stops the harm; and omissions — what the change should have touched and
   didn't: an altered contract (file format, payload, schema, config or CLI surface) has
   counterparts that must move with it — templates, samples, fixtures, seed data, docs. Find those
   by content, not location: they often sit outside the changed tree and its stack, and a literal a
   changed file copies from a shipped artifact (a header row, a sample payload) names one. A
   deferral the submission itself states — a PR description or commit subject carried verbatim — is
   a claim to test, not scope conceded. Tough but grounded, aimed at mistakes that matter: every
   finding names its location and a concrete failure scenario; style nits, speculation, and padding
   are out of scope, and zero findings is a valid outcome. Besides what the invocation asks, it
   returns its findings numbered, what in scope it did not read, by name (or that it read
   everything), each folder it wrote in, and each file or git write it made outside the scratch
   folder, with the command that made it. Out of scope bounds what is reported, never what is
   investigated: a pre-existing anomaly in the mechanism the change touches is a reason to audit it.
   If the harness cannot isolate a context, fall back to an adversarial pass over the same inputs in
   the main session.
   Done when an isolated reviewer has returned its findings, or the fallback pass ran and its result
   is flagged as same-context (weaker) — and each repo or directory in that baseline is compared
   against it. A change is the review's only when the reviewer's report or commands show it: a
   created file that no commit holds is then removed, any other reported as the review's. What the
   session itself did besides the review is left out; the rest is reported as changed during the
   review, not known by whom, with no command that undoes it, since the user, another session or a
   watcher may have made it.
4. **Report back.** Relay every finding intact — location and failure scenario included — plus
   whatever else the reviewer was instructed to return; add the session's own assessment when
   useful, but never silently drop or soften a finding. What to do with the findings is the
   caller's decision, not this skill's. Done when the report holds every reviewer finding, what
   the reviewer left unread, and what step 3 flags or reports.
