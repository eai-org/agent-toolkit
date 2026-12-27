# How much each skill matters

How much care and how many tokens each skill deserves, for any agent that reviews, tests or edits
this toolkit. Weigh it with common sense, case by case. It never says which skill to improve first.

The more a skill matters, the more a mistake in it costs: a change to it deserves more checking,
and a doubt about it more testing. The less it matters, the fewer tokens it is worth: fewer test
runs, and less work on small problems. In any skill or rule, a rare problem is fixed only when the
fix is extremely cheap, or when the problem loses data or leaks a secret.

Most important first:

1. **The other skills are written and changed with these**: `compact-docs-writer`,
   `compact-skill-creator`, `self-improve`. A mistake here ends up in every skill changed
   afterwards.
2. **Many other skills call these**: `explain-in-simple-language`, `use-conversational-language`.
   A mistake here shows in what all of them write.
3. **People run important tasks on these every day**: `fetch-ticket`, `refine-ticket`,
   `create-implementation-plan`, `harden-artifact`, `ensure-self-contained-doc`, `prepare-prompt`,
   `grill-me`, `self-review`, `fresh-eyes-review`, `review-code-assistant`, `refine-pr-review`,
   `fetch-pr-review`, `maintainer-review`.
4. **Rarely used, but a whole project relies on the result**: `context-checkup`, `memory-doctor`,
   `agentify-project`.
5. **Every skill not named here**: care and effort as usual.
6. **Not worth many tokens**: `verify-understanding`.

Keep `grill-me` lean and change it little: it works because it is short.

A rule loads in every session of whoever installed it, so a mistake in one reaches all their work.

Only the owner moves a skill to another group.
