---
name: cheap-model-test
description: Test a skill or rule of this repo on a cheaper model and say where it fails. Use when asked to test a skill or rule on a cheap model or to check that it still works there.
argument-hint: "[skill or rule names]"
license: MIT
metadata:
  version: "0.1"
  internal: true
---

# Cheap-model test

Target: $ARGUMENTS

Run the whole procedure of
[CHEAP-MODEL-TEST.md](../../../test/cheap-model-test/CHEAP-MODEL-TEST.md) on the target yourself:
write the tasks, run the test, confirm or reject each counted failure. The user runs no command and
is asked nothing on the way.

- A name is the directory `skills/<name>/` or the file `rules/<name>.md` of this checkout. Several
  names: one test each.
- No name: every skill and rule changed since the merge base with `origin`'s default branch,
  uncommitted changes included; none → ask which one to test.
- The test itself edits no skill and no rule.

End with a short answer in the chat, not a pointer to the log: does it pass; each confirmed failure
as one line saying which sentence was not followed and what the model did instead; which parts no
task covered or stayed untested; what it cost. Then the path of `report.md`.

With a confirmed failure, close with one question: shall I fix it here? On a yes, follow the fix
attempts and their proof (steps 4 and 5 of "The per-item agent") and "What a sweep may change" in
[MODEL-SWEEP.md](../../../test/model-sweep/MODEL-SWEEP.md), on this working tree. Make no cuts and
no other fixes, and commit nothing. Show the diff with the results before and after, and name each
failure that stays unfixed.
