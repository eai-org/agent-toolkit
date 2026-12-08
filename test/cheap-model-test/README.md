# cheap-model test

Runs one skill or one rule on a cheaper model and reports where it fails. Our skills and rules are
written on the strongest models, and this checks that they still work on Haiku. It edits nothing,
so it can run after any edit to a skill or rule. It calls models, so it costs tokens.

This page is the short version for a person. The full rules, for the agent session that runs the
test, are in [CHEAP-MODEL-TEST.md](CHEAP-MODEL-TEST.md).

## What it does

The test runs the skill or rule on Haiku at low effort, on tasks written for it. Each run is a
fresh headless Claude Code run in an empty temp folder. That folder holds only the tested skill or
rule, the skills it depends on, and the task's files. The run has no user rules, no memory, no MCP
server and no shell, so the result depends only on the tested text.

A separate agent then judges each run against the text of the skill or rule. The report says which
sentence was broken and quotes the transcript.

A task counts as a failure only when Haiku fails it twice in a row. The task then runs once more
on Haiku at medium effort and once on Opus:

- Opus passes: the text is unclear for a cheaper model.
- Opus fails too: the task itself is probably wrong.

## How to use it

It needs a logged-in `claude` CLI and `python3`. From a linked git worktree inside a Bash sandbox,
run the commands outside the sandbox: the logs go to the main checkout.

1. Write a task set: one folder per task, with a `task.json` and an optional `fixture/` folder of
   files. In practice, ask your agent session to write the tasks by following
   [CHEAP-MODEL-TEST.md](CHEAP-MODEL-TEST.md). A `task.json` looks like this:

   ```json
   {
     "kind": "real-task",
     "target": "the part of the skill or rule this task aims at",
     "prompt": "the first user message, exactly as a user would type it",
     "expect": "what a correct run does and must not do"
   }
   ```

2. Run the test from the repo root:

   ```sh
   python3 -I test/cheap-model-test/run.py run <skill dir or rule file> --tasks <task-set-dir>
   ```

3. Read `report.md`. The command prints its path. All logs are in `test/cheap-model-test/runs/`,
   which is gitignored.
4. Check each counted failure against its transcript, then confirm or reject it. A failure counts
   only once it is confirmed:

   ```sh
   python3 -I test/cheap-model-test/run.py confirm <run-dir> <task-id> confirmed|rejected "<reason>"
   ```

5. After you edit the skill or rule, run the same tasks again and compare with the first run:

   ```sh
   python3 -I test/cheap-model-test/run.py run <skill dir or rule file> --mode recheck --baseline-run <first run dir>
   ```

## Kinds of task

| Kind           | What the model does                             | For a skill that                     |
| -------------- | ----------------------------------------------- | ------------------------------------ |
| `real-task`    | a real task in the temp folder                  | only reads and writes local files    |
| `played-user`  | the same, with a second model answering as user | asks the user questions              |
| `walk-through` | says step by step what it would do              | needs a shell, a tracker or a forge  |

A rule is tested with a `real-task` or `played-user` task that tempts the model to break the rule
and never mentions it.

## Settings

[config.json](config.json) holds the models, the effort levels, the tools each kind of task gets,
and the limits: the cost cap and time limit per run, and the number of retries.

`python3 -I test/cheap-model-test/run.py selfcheck` checks the script itself without a model call.
Run it after an edit to `run.py`.
