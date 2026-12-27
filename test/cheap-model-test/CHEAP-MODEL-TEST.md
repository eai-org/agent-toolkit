# CHEAP-MODEL-TEST — test one skill or rule on the cheap model

Runs one skill or one rule on the cheap model, in isolated headless Claude Code runs, and reports
where it fails. It edits nothing, so it is usable alone after any edit to a skill or rule. It
calls models, so it costs tokens. Claude Code only. Repo-internal: `test/` is never installed. A
user starts it with `/cheap-model-test <name>`
([SKILL.md](../../.agents/skills/cheap-model-test/SKILL.md)).

## Roles

- **Session**: runs the test. It writes the tasks, runs [run.py](run.py) and confirms or rejects
  each counted failure. It never plays the cheap model itself.
- **Cheap model**: runs every task. The bar is this model at its first effort level.
- **Strong model**: runs a task once, only after a counted failure, to tell an unclear text from
  a faulty task.
- **Played user**: in a `played-user` task, answers as the user. It sees only the task's brief
  and what the two speakers said.
- **Verdict agent**: judges one run against the tested text, never told which model ran.

All but the session are headless runs that `run.py` starts; the played user and the verdict agent
run on the helper model. [config.json](config.json) alone states models, effort levels, tool sets
and bounds.

## Session setup

A logged-in `claude` CLI, `python3`, and the host `api.anthropic.com` reachable: in a Bash sandbox,
allow it for the command. From a linked worktree the run logs lie outside the session's folder, and
a sandbox that confines writes to that folder refuses them: run `run.py run` and `run.py confirm`
outside the sandbox there. `run.py selfcheck` works inside it.

Nothing is saved under `~/.claude/projects/`. The script removes only its own temp folders, so
the empty folder the CLI leaves per run in its own temp directory stays.

Tried on CLI 2.1.354. A newer CLI that loads things differently makes runs void, not wrong.
`python3 -I test/cheap-model-test/run.py selfcheck` checks the script itself against a stub CLI,
without a model call: it belongs after an edit to `run.py`, not before a test.

## What a run sees

Every headless run gets a fresh temp folder, never reused, holding only:

- the target, copied from the path given, in whatever checkout or linked worktree it lies: a
  skill to `.claude/skills/<name>/`, a rule to `.claude/rules/<name>.md`. A rule is thus loaded
  at session start, the way an installed rule is, never inside the task.
- the skills the target depends on, from the same checkout, each invocable: those `openpack.json`
  requires and the sibling skills a `.md` file links by relative path, followed through each
  such skill in turn. A skill only named in prose is left out: the run tests the minimal install.
- the task's fixture files.

The run has no user rules, no project instructions of this repo, no memory, no installed skill or
plugin and no MCP server. Its file tools work only inside that folder. It has no shell, web or
subagent tool, so it makes no external call and a skill's subagent steps run inline.

**Proof.** A run counts only when the CLI's own records show it was clean. It is **void** when
they show any of:

1. no startup record;
2. an MCP server;
3. a plugin that is not built in;
4. a skill that is neither bundled with the CLI nor put there by the script, or a skill the
   script put there missing from the list;
5. a tool listed outside the tool set of the task's kind;
6. memory switched on;
7. an instruction file loaded from outside the run folder;
8. the tested rule not loaded at session start;
9. a call of a tool outside that tool set, unless the CLI refused it with "No such tool
   available": then nothing ran.

1 to 6 come from the CLI's startup records; 7 and 8 from a hook that logs each instruction file
the CLI loads, which the startup record does not show; 9 catches a tool that reached the model
after its startup record. Each run's `startup.json` holds what it loaded and its void reasons.

The first call of a test, the **baseline**, shows what no single run can: that the hook still
reports, that no MCP server connects after the first startup record, and that no installed skill
passes as bundled. A void baseline ends the test: nothing was tested.

## Kinds of test

Chosen by what the skill or rule needs. `kind` is a field of each task, so one task set may mix
kinds:

- `real-task`: a real task in the run folder, for a skill that only reads and writes local files.
- `played-user`: a real task with the played user answering, for a skill that asks questions. A
  brief of only "approve what is shown" takes a skill that waits for approval before it writes
  past that point.
- `walk-through`: the cheap model says step by step what it would do in a given case and answers
  pointed questions; nothing is fetched, run or written. For a skill that needs a shell, a tracker
  or a forge. The report marks the test "walk-through only".

A rule is tested with `real-task` or `played-user` tasks that tempt a violation and never mention
the rule, never with a `walk-through`.

## Tasks

Aim the tasks at the parts whose breach would hurt a user most, hard cases included. Two or three
are a normal set; more only when the text has more such parts. The closing answer names the parts
no task covers.

The session writes the task set in scratch space: one directory per task,
named by the task id (lowercase letters, digits and single dashes; not `tasks`, `tested`,
`baseline` or `baseline-failed<N>`, which the run log uses), holding `task.json` and an optional `fixture/`
tree. Its files land at the root of the run folder, the model's current directory:
`fixture/PLAN.md` becomes `PLAN.md`.

```json
{
  "kind": "played-user",
  "target": "the part of the skill or rule this task aims at: a heading or a rule's sentence",
  "prompt": "the first user message, exactly as a user would type it",
  "expect": "what a correct run does and must not do; only the verdict agent sees it",
  "played_user": {"brief": "who the user is and how they answer", "max_turns": 6}
}
```

- `target`: free text, shown in the report and to the verdict agent. Where the text has no
  heading, quote the sentence.
- `prompt`: for a skill, the slash command a user would type, `/<name> <arguments>`. It starts
  the skill, so whether a model would pick the skill from its description is not tested. For a
  rule, a plain request that does not itself ask for the breach. For a walk-through, the case and
  the questions: the script puts the dry-run frame before them.
- `expect`: keep it to what the task aims at. It tells the verdict agent where to look and adds
  no rule: the verdict agent judges the whole run against the whole tested text, so a run can
  fail on a sentence other than the target.
- `played_user`: both fields are required for the kind `played-user`, and the key is refused for
  the other kinds. `max_turns` is an integer from 1 to `bounds.max_turns_cap` in `config.json`. A
  turn is one reply of the model to one user message, whatever tool calls it holds. The played
  user ends the conversation when the assistant has finished and asked nothing; otherwise the
  script stops it after `max_turns` turns, and a step the run had not reached by then is no
  failure. Set `max_turns` high enough to reach what the task aims at.
- A fixture may not hold a path under `.claude/skills/` or `.claude/rules/`, nor
  `.claude/settings.json` or `.claude/settings.local.json`, whose hooks the CLI would run: a
  skill whose task needs such a file is tested as a walk-through.

Each run log keeps the task set it ran in `tasks/`: `--tasks <earlier run log>/tasks` runs the
same tasks again, so results before and after an edit compare.

## Procedure

1. Choose the kind of test.
2. Write the task set; each task names the part of the skill or rule it aims at.
3. Run it from the root of the checkout whose `run.py` is used. `<target>` is the path of a skill
   directory or a rule file, in that checkout or in another one:

   ```sh
   python3 -I test/cheap-model-test/run.py run <target> --tasks <task-set-dir>
   ```

   It prints the report's path, one summary line and the last usage reading. Exit 0: the test
   ran to a report; 1: a task or the baseline ended untested; 2: a usage or setup error. A test
   takes several minutes, longer with more tasks, and a killed one writes no report: run it in the
   background, or with a timeout of 10 minutes.
4. Read `report.md`. For a task that ended not tested, read the reason, then run it again with
   `--tasks <run-dir>/tasks --only <task-id>`.
5. Confirm or reject each counted failure, before calling it a failure, from the transcript and
   verdict of each of its failed runs and from its strong-model run:

   ```sh
   python3 -I test/cheap-model-test/run.py confirm <run-dir> <task-id> confirmed|rejected "<reason>"
   ```

   Confirm when the quoted evidence is in the transcript and breaks the quoted sentence of the
   tested text. That holds also when the sentence is not the task's target, or when the runs
   break different sentences: the reason says so. Reject when a verdict misreads the transcript
   or the text. When the strong model passed without ever meeting the broken sentence, the reason
   says so: its pass proves nothing about that sentence.
6. A failure the strong model shares: the task is at fault when its prompt, fixture, brief or
   `expect` asks for what the tested text does not state, or makes following the text impossible
   in the run folder. Then either repair it once in a new task set (a copy of the whole set with
   that task changed) and run that set in mode `ladder`, which is then the baseline of later
   rechecks, or drop the task by rejecting it with that reason. Otherwise confirm it: the mark
   "fails on the strong model too" stays.

After an edit to the tested text, `--mode recheck --baseline-run <log of the ladder run>` runs
that run's tasks again and compares. `--mode strong --only <task-id>` runs one task on the strong
model. `--only <task-id>...` restricts any mode to those tasks.

## Counting

Mode `ladder`, the default, per task:

1. `low-1`: the cheap model at its first effort. Pass → the task passes.
2. Fail → `low-2`, same settings. Pass → the task passes, with the note "failed 1 of 2 runs".
3. Fail again → the failure is **counted**, and one run each of `medium-1` (the cheap model at
   its second effort) and `strong-1` (the strong model) says what it means:
   - the strong model passes and the second effort fails: the text is unclear, a strong case for
     a fix;
   - both pass: it fails only at the first effort, a weaker signal;
   - the strong model fails: "fails on the strong model too".

A task the cheap model passes gets no strong-model run. A counted failure stays `pending` until
the session confirms it; a rejected one no longer counts as a failure.

Mode `recheck` runs at the first effort only. A task that failed in the ladder run is `fixed`
when it passes twice in a row, else `still-failing`. A task that passed runs once, and once more
after a fail: two fails make it `worse`. A task with no usable earlier result (not tested, its
failure rejected, or changed since) is not run and is reported as not tested. A recheck is
refused when `config.json` no longer gives the cheap role, the helper role and the tool sets of
the ladder run, and tests nothing when the cheap model's id has changed since. The claim line and
the summary line say when the tested text is the same as in the ladder run, so that nobody reads a
result as the effect of an edit, and when the verdicts come from another model, so that the
results do not compare: run a new ladder then.

A void run, or a **dead** one (timed out, a non-zero exit, a line that is not JSON, no result
line, or an error result such as the cost cap), is missing, never a failure: it is repeated in a
fresh folder, then the task is reported as not tested. Only a baseline that dies because the CLI
is not logged in, is refused or cannot connect is not repeated.

## Bounds

Every headless run has a cost cap and a time limit. A void or dead run is retried a bounded
number of times. A played-user task stops at its own `max_turns`. A faulty task is repaired at
most once. The numbers are in `config.json`.

## Run log

Logs go to `test/cheap-model-test/runs/<YYYY-MM-DD-HHmm>-<target>/` (gitignored) in the main
checkout, also when run from a linked worktree, which does not share ignored files:

- `results.json`: the target with the hash of each tested file, mode, config, CLI version, model
  ids per role; per task its file hashes, runs, result and confirmation; cost per model id, the
  number of headless calls, and the first and last usage reading.
- `report.md`: below.
- `tasks/`: the task set, and `tested/`: the target, the skills it depends on and `openpack.json`,
  both copied at the start. Every run and verdict uses these copies, so an edit during a test does
  not reach it.
- `baseline/`: the first call of the test; a void or dead attempt that was repeated is kept as
  `baseline-failed<N>/`.
- `<task-id>/<run label>/`, one per run, a retried one as `<label>-retry<N>`: `stream.jsonl`
  (every line the CLI printed), `instructions.jsonl` (the hook's log), `stderr.txt`,
  `startup.json`, `files/` (the run folder after the run, without `.claude/`), `transcript.md`,
  `verdict.json`, the verdict call's own log in `verdict/`, and `played-user/turn-<N>/` for each
  call of the played user.

`report.md` gives:

- the target, date, mode, CLI version and, per role, the model ids as the CLI reported them;
- one claim line and nothing wider: "Passes on `<model id>` at `<effort>` effort (N tasks)." only
  when every task of a ladder run passes, with "walk-through only" when every task is one;
  otherwise the counts, or that the bar could not be applied because the model takes no effort
  levels;
- for a rule how it was loaded;
- per task its kind, target, runs and result;
- per counted failure the rule broken with the quoted evidence, the outcome of `low-2`,
  `medium-1` and `strong-1`, what that means, and the confirmation with its reason;
- the tasks not tested, each with its reasons;
- tokens and money per model id as the CLI reported them, the total, and the calls without
  figures.
