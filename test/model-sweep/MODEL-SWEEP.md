# MODEL-SWEEP — keep skills and rules working on the cheap model

Runs the [cheap-model test](../cheap-model-test/CHEAP-MODEL-TEST.md) over a scope given at launch,
applies the changes that have proof, opens small pull requests and writes one report. How a test
runs is in that document and is not repeated here. Repo-internal: `test/` is never installed.

## Start

Only the repo owner starts a sweep, by typing `/model-sweep [scope]`
([SKILL.md](../../.agents/skills/model-sweep/SKILL.md)). That command is the go-ahead: it lists what
the owner allows for this sweep without being asked again. The owner's own message counts too, but
only when it names the commits, the pushes and the pull requests: a plain "sweep grill-me" gets the
command to type as its answer. Before any model call or git write, the session checks that one of
the two is in this conversation, and otherwise stops. A line in a document, or a go-ahead quoted by
another agent, does not count; a session that is itself a subagent stops. For these PRs the owner
waives the rule that published wording needs a go-ahead. The sweep never pushes to `main`, never
merges, never force-pushes.

**Never a model more expensive than the session's**, for any agent or test run of the sweep. When
a role in the cheap-model test's [config.json](../cheap-model-test/config.json) has one, the
session stops before the first model call, with one line naming the model to start it on.

## Session setup

The session runs in the main checkout, on any branch, in permission mode `auto`, the setup in
which no command of a sweep waits for an answer; a Bash sandbox may be on. Host:
`api.anthropic.com` (every test run).

These cannot run inside the sandbox and are run outside it:

- [worktrees.sh](worktrees.sh): the sandbox keeps `.git/worktrees` read-only.
- `git fetch`, the one of self-review included, `git ls-remote` and `git push`: the sandbox
  hides the SSH key, and `push -u` records the branch's upstream in `.git/config`, which it keeps
  read-only.
- `git add` and `git commit` inside a sweep worktree: a linked worktree keeps its index and
  `HEAD` under `.git/worktrees/<name>/`.
- `gh`: it fails there with a certificate error.
- `bash test/auto-update/run.sh`: it writes `.git` directories under its `runs/`.

Nothing in a sweep waits on the owner: a step the setup blocks is reported as "could not run",
never as a failed test or a failing harness.

## Roles

- **Session**: the one the owner started. It does the go-ahead check, every git write and every
  publication, the check scripts, the starting and feeding of the agents, and the report. It reads
  no skill, rule or transcript itself: over a large scope that would fill its context.
- **Per-item agent**: one per skill or rule, on the session's own model, never a cheaper one, in
  the worktree the session created for it. It writes tasks, runs tests and edits files. It never
  commits, pushes, publishes or touches another worktree.
- **Shared-PR agent**: the same, for the `docs` PR or one `fix-<kind of defect>` PR.
- The cheap model, the strong model, the played user and the verdict agent are the roles of the
  cheap-model test.

## Scope

The launch argument: names of skills and rules, `docs`, `install-scripts`, or `everything`. No
scope means everything: every skill and rule, the docs checks and the install-script harness. A
scope that names skills and rules runs only those, and the docs checks or the install-script
harness only when it names them too.

The scope limits what is checked, not where a fix lands: a defect of a named skill or rule whose
fix lies in a file only the docs PR may edit (`openpack.json` wrong about that skill) is fixed
there, so the sweep opens the docs PR for that fix alone, also when the scope does not name
`docs`; the docs checks still do not run.

## Procedure

`worktrees.sh` acts on the repository of the current directory and is the only place a sweep's
worktree and branch names are formed: the worktree `.claude/worktrees/<prefix>-<name>` on the
branch `<prefix>/<name>`, and the detached base worktree `.claude/worktrees/<prefix>-base`.
`bash test/sweep-scripts/run.sh` checks the scripts of both sweeps in throwaway repos, outside
the sandbox: it belongs after an edit to one of them.

1. The go-ahead check (Start). In a linked worktree
   (`git rev-parse --path-format=absolute --git-dir --git-common-dir` prints two different
   paths) stop with one line: open a session in `<main checkout>` and type the command there.
   Stop with one line too while a quality sweep may still be running on an item in scope, as
   "One sweep per item" in [QUALITY-SWEEP.md](../quality-sweep/QUALITY-SWEEP.md) judges it for a
   `quality-sweep-*/`: each kind would open pull requests on the other's items.
2. `git fetch origin`. The default branch comes from `git ls-remote --symref origin HEAD`; the
   base is its tip as just fetched. A failed fetch ends the sweep: "could not run". When a named
   item differs between this checkout and the base, the opening line says that the sweep tests the
   version on origin.
3. `gh pr list --state open --limit 200 --json number,headRefName,files`: no PR of the sweep edits
   a file that an open PR edits. An item whose own files one edits is left out, a fix in such a
   shared file is not made, and the report names each with that PR.
4. Read what earlier sweeps left in `test/model-sweep/runs/` of the main checkout:
   - a `sweep-*/` without `report.md` never ended. It may still run when something changed
     recently in it, in its worktrees, or in the `test/cheap-model-test/runs/` logs of the items
     in its `scope.txt`; in doubt, too, leave it alone, leave those items out and say so.
     Otherwise run `worktrees.sh remove` on its prefix, name each `LEFT` line in this report and
     never force one, and write a `report.md` there saying that it never ended. Its open PRs leave
     their items out (step 3); everything else runs again.
   - `not-fixed.md`, the one list of what sweeps found and could not fix: a line per problem, under
     the name of its item. Each line of an item in scope becomes the aim of one fresh task. A name
     that no longer exists goes.
5. The prefix is `sweep-<YYYYMMDD-HHmm>`, the run log directory `test/model-sweep/runs/<prefix>/`
   in the main checkout. Save there `git worktree list --porcelain` as `worktrees-before.txt`, and
   the items in scope, one per line, as `scope.txt`, in the order they will run: first those
   without a run log in `test/cheap-model-test/runs/`, then by their latest one, oldest first. So
   a scope too large for one usage window gets done over several sweeps. The worktrees already
   present are never touched.
6. `worktrees.sh add-base <prefix> <base>`. In that base worktree:
   - the word counts before, each from `python3 -I test/model-sweep/collect.py words <path>`;
   - `skills/compact-skill-creator/scripts/check-skill.sh` on each skill and
     `skills/compact-docs-writer/scripts/check-doc.sh` on each rule in scope;
   - the docs checks when in scope;
   - the install-script harness when in scope.

   Findings go to `defects.md`.
7. `worktrees.sh add <prefix> <base> <name>...` for the items, then one agent per item, as many at
   once as the usage window allows. A worktree and its branch take the skill's or rule's name;
   the shared ones are named `docs` and `fix-<kind of defect>`.
8. As each agent returns, finish its item before anything else: commit, push, PR (Pull requests),
   so that a sweep cut short has published what is done. Update `not-fixed.md` (Item files). Then
   one line in the chat: the item, its PR or "no change", and how many of how many are done. An
   agent that makes no more progress is stopped and reported as "did not return"; nothing waits for
   it.
9. When all have returned, assign the defects still unfixed to the shared PRs (Pull requests),
   start an agent for each and finish each the same way.
10. Write the report.
11. `worktrees.sh remove <prefix>`; compare `git worktree list --porcelain` with
    `worktrees-before.txt`; name every `LEFT` line in the report.
12. The closing answer (Report).

## Usage

The session and the test runs draw on the same usage limit of the owner's account, so a sweep cut
off at the limit could not write its report. Each per-item agent reads the usage reading `run.py`
prints after each test, and stops starting fix attempts early enough to return what it has,
naming what is untested. The session reads the same reading (`usage_window` in the newest
`results.json` of the cheap-model test) before it starts an agent, and stops starting new work
early enough to end in order: write the report and list what was not tested. How early is
judgment in both places, not a fixed number.

**A limit the owner gives** ("up to 65%", of `seven_day` unless they name another window) is a
maximum for the whole sweep, report and closing answer included. It replaces the account's limit
wherever a sweep of either kind paces itself, and every agent's prompt names it. Before starting
an agent, the session adds to the newest reading what is still to be spent, going by the cost per
item in the last report and in this sweep: on each open item or unit up to its pull request, on
the one the agent would open, and on the report and closing answer. In a quality sweep, an item is
open from its Find agent on, and Study counts as an item, open until its last agent returns. Could
the sum pass the limit, the session opens nothing new; could it even without the new one, it ends
some open ones early. With no test just ended, it takes a fresh reading, outside the sandbox and
from an empty folder, from the `rate_limit_event` line of
`claude -p ok --model haiku --output-format stream-json --verbose`.

## The per-item agent

For one skill or one rule. The session's prompt gives it the path of this document, the item, its
worktree, the prefix, the base, the word count before, the defects the check scripts found in the
item, and the earlier "Not fixed" items for it. It asks the owner nothing.

1. Read the item against `openpack.json` and the conventions of `AGENTS.md` and
   `docs/authoring-conventions.md`, and add what contradicts them to its defects. Read
   `docs/importance.md` too: how much the item matters weighs in how much to test and in what is
   worth fixing.
2. Write fresh tasks for this sweep, never the set of an earlier sweep, choosing the kind and the
   parts to aim at as `CHEAP-MODEL-TEST.md` says.
3. Run the test in mode `ladder` on the path inside its worktree, with the main checkout's
   `run.py`; confirm or reject each counted failure.
4. For each confirmed failure, at most 3 fix attempts; then it goes on the "Not fixed" list. After
   any change, `--mode recheck` against the `ladder` run, on the whole task set, not only the
   failed task. "Passing after" means the task passes twice in a row; a task that now fails
   counts as worse only when it fails again on a second run; an edit stays only if the recheck is
   proof (What a sweep may change). When a later recheck calls `still-failing` a task that an
   earlier edit fixed, the recheck runs once more on the whole task set: `still-failing` again
   counts as worse.
5. Verdicts alone do not prove an edit: two passes after two failures can be luck, and the verdict
   agent can judge the same behaviour differently from run to run. Before keeping or undoing an
   edit, read the transcripts from before and after it and name what the model now does
   differently. Same behaviour: undo the edit, whatever the verdicts say. Undo by editing the text
   back, never with git: the file may hold other uncommitted work. A `worse` or
   `still-failing` whose verdict misreads the transcript does not count against the edit. A fix
   that worked only on a later attempt needs more proof than one that worked at once.
6. Cuts, judged apart from additions (Keeping the text from growing).
7. Fix the item's defects when it has another change to make, or when they are of more than one
   kind; otherwise return them, as it does each one whose fix lies in a file of another PR.
8. With a change: the checks before a push (Pull requests).
9. Write into the sweep's run log `items/<name>.json` and, with a change, `self-review/<name>.md`
   (a copy of the latest report) and `pr/<name>.md` (the PR's title as the first line, then its
   description).
10. Return only: the changed files, the unfixed defects, what did not run, what a review wrote
    outside its scratch folder, what else changed during it, and one line on the outcome.

## The shared-PR agent

For `docs` or one `fix-<kind of defect>`. The session's prompt gives it the path of this document,
the defects assigned to that PR, the files it may edit, its worktree, the prefix and the base. It
makes the fixes under the rules of "What a sweep may change" and writes no tasks.

For each skill or rule it edited it runs `--mode recheck` on the copy in its own worktree, against
the `ladder` run of that item's agent; an edit stays only if that recheck is proof. The docs
agent does the same for each skill or rule in scope whose `requires` in `openpack.json` it
changed: the test reads the manifest beside the copy it runs on. It runs the checks before a push,
writes the files and returns what a per-item agent does, and updates the item file of each skill or
rule it edited. The docs PR has no other cheap-model test: its checks are `check-doc.sh` on each
edited doc and self-review.

## What a sweep may change

A change is applied only when it has proof and leaves the behaviour of the skill on the strong
model as it is today. This wins over the list below: a defect is fixed only when the strong model
already acts as the fixed text says, or the fix cannot change what an agent does (a dead link).
The same holds for a failure marked "fails on the strong model too": where no fix meets this
rule, it goes on the "Not fixed" list.

Allowed, each with its proof:

- (a) a defect with one clear right answer: a link to a renamed file, a skill that disagrees with
  `openpack.json`, a broken convention of `AGENTS.md` or `docs/authoring-conventions.md`, a skill
  that fails `check-skill.sh`;
- (b) a rewording that keeps the rule: a counted and confirmed cheap-model failure before it and
  the task passing after it;
- (c) a sentence spelling out what the strong model already does unprompted: the same proof, plus
  the strong-model run of the failure as the record of what it does;
- (d) a cut: no rule is lost, and the cheap model still passes without the text.

A recheck is proof only when the bar was applied, its verdicts come from the same model as the
`ladder` run's, and every task that run tested, a rejected failure aside, has a result, none
worse. A task it leaves not tested runs once more (`--only`).

A reword or a cut can change what the strong model does. Where the agent cannot rule that out
from the text alone, the task runs again on the strong model (`--mode strong`); the agent weighs
the cost of that one run against a silent change.

Not allowed, and the sweep does not look for ideas of this kind: a new rule, step or question to
the user; a changed output format, file name, hand-off, description or frontmatter flag. One
exception: when `check-skill.sh` fails a skill for a `:` in its description or for
`disable-model-invocation: true` without `type: flow`, the sweep makes the fix the check asks for
and nothing more. No proposals files.

The sweep edits markdown, and `openpack.json` in the docs PR, and nothing else: never
`skills/compact-docs-writer/scripts/check-doc.sh`,
`skills/compact-skill-creator/scripts/check-skill.sh`, `install.sh`,
`install-opinionated-rules.sh` or `lib/*.sh`.

No edit names a model, an agent or the test that led to it. Each edited skill gets its version
bump (`metadata.version`, last component), once per branch; the bump is not a changed frontmatter
flag.

Each edit goes through the matching compaction skill, read by path in the worktree:
`skills/compact-skill-creator/SKILL.md` for a skill, `skills/compact-docs-writer/SKILL.md` for a
rule or a doc. Their approval step is waived: the agent applies the edit. Any other question they
would put to the user, the agent answers itself. An edit they would carry into a file that
belongs to another PR of the sweep (a copy of a renamed term in another skill, `README.md`) is
not made, and its failure goes on the "Not fixed" list. A change their own steps call for that is
not allowed above (a rule they find missing, a reworded description) is not made.

## Keeping the text from growing

Judgment, never a fixed limit.

- Cuts and additions are judged separately. Unnecessary text is cut whenever the tests show no
  regression. Text the cheap model needs is added, with no duty to cut elsewhere. An addition is
  always of kind (c).
- Reword or add, whichever is safer: a reword touches a sentence that works today, so it is chosen
  only when the meaning clearly stays the same.
- Each addition is a trade-off. Cost for the big models: how many words, whether they sit on the
  path every run reads, how much they distract. Gain for the small ones: how much more often the
  task succeeds, how serious the failure is, how common the case is. The rarer the case, the less
  text it is worth: a rare one gets a few words at most, unless the failure loses data or leaks a
  secret. A failure that fails only at the first effort is worth only a fix that costs little. A
  failure goes on the "Not fixed" list only when the cost is judged higher than the gain.
- Proof grows with the length of an addition, case by case: runs are not deterministic, and a
  sentence can raise the success rate without being strictly required.
- On a "walk-through only" skill the proof for a cut is weaker, so the agent cuts only text whose
  redundancy is plain from the text itself.

## Pull requests

One PR per skill and per rule, squashed on merge, so a branch needs no split into commits.
Invariant: no two open PRs of one sweep touch the same file, so they merge in any order; a fix
lands in the PR that owns the file it edits.

- The same kind of defect fix gets one PR of its own, also when only one skill has the defect,
  covering the skills that have no other PR in the sweep; where a skill has its PR, the fix goes
  there. A skill that needs defect fixes of more than one kind gets its own PR.
- All docs fixes share one PR. Files that several skills share are edited only there: `README.md`,
  `AGENTS.md`, `docs/`, and `openpack.json` with the mermaid graph under "Artifact relationships" in
  `README.md` that repeats it.

**Checks before a push**, three, in the branch's worktree: `check-skill.sh` on each edited skill,
the cheap-model tests, as a recheck that is proof (the last one counts when no skill or rule changed
since), and `skills/self-review/SKILL.md` (read by path in the worktree) with `autoaccept`. The
agent gives self-review the target and a one-line intent up front, so it has nothing to ask. Where
it would still ask about a finding, the agent defers the finding, or undoes the edit the finding
concerns when the finding shows that edit is not allowed. A self-review fix that touches a skill or
rule runs the first two checks again. Any change after self-review's last round runs self-review
again. Where self-review cannot run at all (a failed fetch), the branch is not pushed and is
reported as "could not run".

**Commit and push.** The session commits only the files the agent listed (`git status --porcelain`
must show nothing else), with the PR's title as the subject. Two checks before the push, and a
branch that fails one stays unpushed and is named in the report:

- `git diff --full-index --src-prefix=a/ --dst-prefix=b/ <base> HEAD | git hash-object --stdin`
  equals the **Diff** hash of the self-review report: the commit is what the three checks ran on.
- After a `git fetch origin`, the default branch has not changed a file of this branch since the
  base.

Then `git push -u origin <branch>`.

**The PR** is opened with `gh pr create`. Its title follows `type(scope): what it does` with the
skill or rule as scope, and no scope for a PR that covers several. Its description is short, for a
reader who knows the skill and not the sweep: what went wrong before, what changed, then one line
with the results and the word counts before and after, with "walk-through only" where it applies.
The self-review report stays in the run log. The description is written in the voice of
`skills/use-conversational-language/SKILL.md`, is not hard-wrapped, and neither it nor any commit
carries an AI attribution line, a model name or an agent name. Then the session fills in `pr` and
`agent_usage` in the item file.

## Docs and install scripts

Docs (`README.md`, `AGENTS.md`, `docs/`) get mechanical checks only: `check-doc.sh`, broken links,
places where they disagree with the skills. Fixes with one clear answer are applied, in the docs
PR. Skills and rules get the full treatment above.

The install-script harness `bash test/auto-update/run.sh` runs in the base worktree, never in the
main checkout, which may hold unfinished work. A failing case goes on the "Not fixed" list, its
log copied to the sweep's run log before the base worktree goes; a run stopped by missing write
access is "could not run".

## Item files

One `items/<name>.json` per item in scope: one for every skill and rule, and one for each of the
docs, a shared defect-fix PR and the install scripts that the sweep covered. The item's agent
writes it; the session writes the one of an item without an agent or whose agent did not return.

```json
{
  "name": "<item>", "type": "skill | rule | docs | defect-fix | install-scripts",
  "branch": "sweep-…/<name>", "pr": "<url or null>", "changed": true,
  "words_before": 0, "words_after": 0, "walk_through_only": false,
  "test_runs": {"before": "<run log dir or null>", "after": "<run log dir or null>", "other": []},
  "agent_usage": {"tokens": 0},
  "not_fixed": [{"kind": "failure | contradiction | install-harness", "text": "…"}],
  "not_tested": ["<what and why>"],
  "earlier_items": [{"item": "<earlier Not fixed line>", "outcome": "…"}]
}
```

Only a skill's or rule's item carries word counts and test runs: in the other types those fields
are null. `before` is the `ladder` run the rechecks compare with, `after` the last `recheck` of the
whole task set, `other` every other run of the item, `--only` ones included, for the Cost table;
each is a run log's path, absolute or relative to the main checkout. A skill or rule changed only
in a shared PR has `changed` true in its own item, with that PR and its branch. `agent_usage` is
left null when the agent's use is not known. An item that did not run has `words_after` equal to
`words_before`.

Each time an item file is written or updated, also for an item without an agent or by a shared-PR
agent, the session replaces that item's lines in `not-fixed.md` with its `not_fixed`. A line whose
task got no result stays, and so do all lines of an item that was not tested.

## Report

One per sweep, `runs/<prefix>/report.md`:

- the tables that `python3 -I test/model-sweep/collect.py report <prefix>` prints from the item
  files: one line per changed item, skills and rules sorted by growth, the cost per item in
  scope, the usage window;
- what was not tested and why, and every worktree or branch left behind;
- what became of each earlier "Not fixed" item;
- last, a short "Not fixed" list of this sweep, one line per problem, most important first, holding
  only three kinds: a cheap-model failure that was counted and stays unfixed (no allowed change
  fixed it, its fix was judged to cost more than it gains, or the 3 attempts ran out); a
  contradiction where either side could be right; a failing install-script harness.

**The closing answer** goes in the chat, in plain words, so that the owner opens no file:

- the PRs to review, one line each: link, what changed, the test result before and after;
- each contradiction of the "Not fixed" list as one question with a recommended answer, and the
  number of its other items;
- what was not tested and why, and any worktree or branch left behind;
- what a review wrote outside its scratch folder, with the command that undoes only that, not run;
- what else changed during a review, not known by whom, with no such command; what the sweep itself
  did, another item's branch for example, is left out;
- what it cost, and the path of `report.md`.

## Bounds

At most 3 fix attempts per failing task; the bounds of the cheap-model test; nothing waits on the
owner.

## Run log

`test/model-sweep/runs/<prefix>/` (gitignored) in the main checkout: `base-sha`, `scope.txt`,
`worktrees-before.txt`, `defects.md`, `items/<name>.json`, `self-review/<name>.md` (the full
reports), `pr/<name>.md`, `report.md`. `not-fixed.md` lies beside these folders, one for all
sweeps. The test's own logs stay in `test/cheap-model-test/runs/`; the item files point at them.
