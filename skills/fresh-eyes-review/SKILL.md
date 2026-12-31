---
name: fresh-eyes-review
description: Fresh-eyes review of a changeset by a fresh-context agent — catches what the authoring context reads past.
disable-model-invocation: true
type: flow
license: MIT
metadata:
  version: "1.13"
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
   touched files, with their prior state when reconstructable.
   When git shows the change, copy each repo it touches to scratch space right away, since the user
   may go on editing, unless the invocation brings a copy:
   [scripts/copy-repo.sh](scripts/copy-repo.sh) `<repo> <new folder>`, plus `<commit> <base>` for a
   fully committed change, so that what the commit lacks shows, or `--staged` when only staged
   changes are under review; with nothing more, it brings all uncommitted work that git does not
   ignore. The prompt names each copy and the repo it replaces, a range by its commits, which
   uncommitted files are not part of the change, and what the script says is missing or different.
   Alongside it, a short statement of what the change is supposed to achieve, when one exists (the
   task as stated, a PR or ticket description); when this session authored the change, never include
   the session's own reasoning, plan, or messages — leaked rationale recreates the blindness the
   fresh context exists to remove. Strip what the change deliberately leaves for later, whatever its
   source: naming it walls off the omissions lens below. Done when changeset and intent are pinned
   down and free of authoring context.
2. **Confirm the prompt.** Assemble the reviewer prompt — changeset, intent, the exclusions,
   no-write rule, mandate and default return of step 3, and any further reviewer instructions the
   invocation supplies (e.g. what to report back). When the invocation supplied changeset, intent,
   and mandate explicitly (e.g. a driving skill), nothing was inferred, so skip the confirmation and
   proceed.
   Otherwise show the prompt to the user verbatim and wait for approval; fold any doubt about an
   inferred changeset into the proposal rather than asking separately. Text emitted before a tool
   call may not be displayed, so never show the prompt and then ask via a question tool in the same
   turn — end the turn with the prompt and a plain-text ask, or embed the prompt in the question
   tool. An edit or an approval that changes what is under review → copy again, to another new
   folder, which the prompt then names. Done when the user has approved the prompt, as shown or
   amended — or the explicit-inputs skip applied.
3. **Spawn one fresh-context reviewer** (a subagent or equivalent isolated session, e.g. a
   non-interactive run of the agent's own CLI with the prompt) with the prompt, free to read any
   surrounding project material — except the paths the prompt lists as excluded, in the copy too:
   any exclusions the invocation supplies, plus, when this session authored the change,
   session-authored files that are not part of it (plans, notes, scratch), since a fresh context
   cannot tell them apart; and, when the change implements a task rather than documents it,
   whichever session authored it, the task's requirements, plan, decisions, handover and earlier
   reviews that are not part of it, unless the invocation has the reviewer read them.
   It writes nothing into the project: it reads and runs in the copy, by absolute path. Tests and
   probes that write, git writes included, run in a folder of the reviewer's own beside the copy
   (`cp -R` of it, or `git init`), with signing, pushes to real remotes and all hooks not under
   test off, and stop when a setup step fails, or their next command can hit the project.
   Dependencies are installed or copied there.
   Nothing there may lead back into the project, such as a link or an editable install: writes would
   land in it, and tests would run its code. What can run only in the project runs there, its side
   outputs (coverage, reports, snapshots) disabled or sent to scratch space, and the report says
   that it may not show the change. Without a copy (no git repo, an ignored document, a script that
   fails), it reads the project, for a committed change with `git show <commit>:<path>`, and probes
   only files that it copies to scratch space itself, never `.git`. When `GIT_DIR`, `GIT_WORK_TREE`,
   `GIT_INDEX_FILE`, `GIT_COMMON_DIR` or `GIT_OBJECT_DIRECTORY` is set, as in a git hook, each of
   the reviewer's shell calls starts with
   `unset $(git rev-parse --local-env-vars | grep -v CONFIG_)`: they point git in any folder at the
   project.

   Before spawning, save the output of [scripts/folder-state.sh](scripts/folder-state.sh) `<folder>`
   in scratch space, for the session's own project, each repo that was copied, and each other folder
   outside scratch space that the reviewer may run in.

   The reviewer's mandate, unless the invocation redirects it (e.g. security only): regressions and
   correctness, including contradictions with surrounding code, rules, or docs — though matching
   surrounding code is not correctness: verify any pattern the change extends or mirrors is itself
   sound, since completing a broken rollout inherits its breakage; ambiguities a reader without
   context would trip on; when an intent statement was given, whether the change does what it says;
   overreach — a restriction the change adds or tightens (a rule, a validation, a guard) that also
   blocks harmless cases: name one, and the narrower condition that still stops the harm; and
   omissions — what the change should have touched and didn't: an altered contract (file format,
   payload, schema, config or CLI surface) has counterparts that must move with it — templates,
   samples, fixtures, seed data, docs. Find those by content, not location: they often sit outside
   the changed tree and its stack, and a literal a changed file copies from a shipped artifact (a
   header row, a sample payload) names one. A deferral the submission itself states — a PR
   description or commit subject carried verbatim — is a claim to test, not scope conceded. Tough
   but grounded, aimed at mistakes that matter: every finding names its location and a concrete
   failure scenario; style nits, speculation, and padding are out of scope, and zero findings is a
   valid outcome. Besides what the invocation asks, it returns its findings numbered, with locations
   as paths in the project, what in scope it did not read, by name (or that it read everything),
   each probe that could not be set up or run (or that there was none), each folder it created, each
   file it created in a folder that was there before, and each file or git write it made outside
   scratch space, with the command that made it. Out of scope bounds what is reported, never what is
   investigated: a pre-existing anomaly in the mechanism the change touches is a reason to audit it.

   If the harness cannot isolate a context, fall back to an adversarial pass over the same inputs in
   the main session.
   Done when an isolated reviewer has returned its findings, or the fallback pass ran and its result
   is flagged as same-context (weaker) — and a second output of `folder-state.sh` for each of those
   folders is compared with the first. A change is the review's only when the reviewer's report or
   commands show it: a created file that no commit holds is then removed, any other reported as the
   review's. What the session itself did besides the review is left out; the rest is reported as
   changed during the review, not known by whom, with no command that undoes it, since the user,
   another session or a watcher may have made it.
4. **Report back.** First delete each copy and folder that this review, its reviewer included,
   created in scratch space, one exact path at a time; in a folder that was there before, only the
   files that the review created. Keep a copy that the invocation brought. Then relay every finding
   intact — location and failure scenario included — plus whatever else the reviewer was instructed
   to return; add the session's own assessment when useful, but never silently drop or soften a
   finding. What to do with the findings is the caller's decision, not this skill's. Done when what
   the review created in scratch space is gone, and the report holds every reviewer finding, what
   the reviewer left unread or could not test, and what step 3 flags or reports.
