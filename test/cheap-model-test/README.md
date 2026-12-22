# cheap-model test

Checks that a skill or rule still works on a cheaper model. We write ours on the strongest models,
and other people run them on smaller ones.

## How to use it

Open a Claude Code session in this repo and type:

```
/cheap-model-test grill-me
```

You can give several names. With no name, it tests every skill and rule that your branch changed.

That is all. The session writes the tasks, runs them on Haiku, checks each failure, and answers in
the chat: does the skill pass, and if not, which sentence did Haiku not follow. The test edits
nothing. If something failed, the session asks whether to fix it.

A test takes a few minutes and uses your Claude usage limit. It needs a logged-in `claude` CLI and
`python3`.

To test and fix many skills at once, and get pull requests, use the
[model sweep](../model-sweep/README.md).

## How it decides

- Each task runs in an empty temp folder that holds only the tested skill or rule, the skills it
  depends on, and the task's files. Your own rules, memory and plugins are not loaded, so the
  result depends only on the tested text.
- A second model compares each run with the text of the skill or rule.
- A task counts as failed only when Haiku fails it twice in a row. The task then runs once on Opus.
  If Opus passes, the text is probably unclear for a cheaper model. If Opus fails too, either the
  task is wrong or the text is unclear for every model. The session checks which.

[CHEAP-MODEL-TEST.md](CHEAP-MODEL-TEST.md) holds the full procedure for agents, and
[config.json](config.json) the models, effort levels and cost limits.
