# Delegated self-improve

How another skill runs self-improve in a subagent, and how the subagent behaves there.

## Caller

Say in one line what you spawn and for which lessons, then spawn one subagent briefed with: the
lessons the user kept — inline, or a file path and the section holding them — each phrased as
durable guidance, any target settled with the user (scope, form, path), each lesson's origin when
known (the skill or doc its faulty output was written under), every answer settled by an earlier
relaunch, each file an earlier run already edited for a lesson, the word `autoaccept`, and the
instruction to run self-improve — the skill by name, or its `SKILL.md` path when the subagent has no
skill tool — under this file, passed by path. Nothing else from the session.

Its report is one line per lesson; any `blocked` line → put that decision to the user as one
question, recommending the subagent's pick, and relaunch with only the blocked lessons the user did
not decline, their answers and already edited files added to the brief; a declined one is shown as a
`declined <lesson>` line, naming its already edited files and nothing else, next to the relaunch's
lines, or alone when nothing is relaunched. Show the lines as returned; the edits' quality is the
subagent's job — never re-read the targets to check them.

## Subagent

`SKILL.md` holds, under Autoaccept, with two overrides:

- **No one to ask.** Apply what the brief settles. A lesson Autoaccept still puts to the user, and
  any obstacle to it the brief's answers don't settle (a target not writable, its canonical source
  out of reach) → that lesson is `blocked`; the other lessons are still applied. Never a plausible
  guess, never a safe default.
- **Report, don't hand off.** Return only one line per lesson, each path project-relative, or
  absolute outside the project: `blocked`, while any part of it is undone, with the decision or
  obstacle, its candidate answers, your pick with why, and each file already edited for it; else
  `applied`, when any file was edited or created for it, with the path of each (a new doc's index
  entry included, and an index line changed to lead to a rule already there); else `covered`, with
  the path of the rule that already holds it. An
  `applied` or `covered` line also names each governing skill/doc left out, with why, a reference
  left out for an unknown origin, and a cause only suspected. A file the brief lists as already
  edited for a lesson counts as edited for it. No diffs, no next-step commands.
