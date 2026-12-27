# Several targets

Only the session writes in the user's repo, so that the results file has one writer and no answer
reports what the run of another target wrote.

Start one subagent per target, all at the same time, as many as the usage window allows, on the
session's own model, which their reviewers use too. Each prompt names no other target and holds:

- the path of [SKILL.md](SKILL.md), the target, its `<dir>`, the user's repo, and with `autoaccept`
  the owner's words for it, quoted;
- the task: that skill from the range in step 1 to step 6, with `autoaccept` also step 7. But it
  asks the owner nothing, writes its entries to `<dir>/entry.md` instead of the results file, runs
  `missing-findings.sh` on that, and leaves to the session the compare of the user's repo, the move
  of the local branch and the line that the reviewers can be compared;
- the return: the answer with its question, the path of that file, what it or its agents wrote in
  the user's repo, and what it pushed; or, at once, only that it cannot start agents of its own.

When one returns, put its entries into the results file as step 5 says, move the local branch as
step 7 says if it pushed, add the outcome to its answer, and show that right away. A message that it
still waits for its own agents is no return.

What goes wrong with one target changes nothing for the others. A subagent that fails or does not
return is started once more, on a newly prepared folder; after that its target is incomplete, and
the session writes that entry.

When subagents cannot start agents, check the targets one after another in the session, and answer
each as it finishes.

Once every entry is written, compare the user's repo with its saved state, leaving out what the
session wrote. The last message holds every answer again, says that each **Merge** holds for its
target alone, reports each unexpected change once, and ends with the line that the reviewers can be
compared, if it is due now.

After a yes for several targets, write changed marks into the entries, then start step 7 for all of
them at the same time, one subagent each, with the owner's words, quoted, and the entry: the one
that checked the target if it can be continued, otherwise a new one. The rest is as above.
