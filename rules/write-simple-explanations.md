---
name: write-simple-explanations
description: Questions, explanations, recaps, and documents a human reads to understand something go through the explain-in-simple-language skill so they are understood on the first read; status one-liners and artifacts written for agents are exempt.
---

Whenever you ask the user a question, the user asks for an explanation or says they did not
understand, or you explain a decision, how something works, why something failed, or give a recap,
or you write a document a human reads to understand something (a ticket review, a status report,
test steps), you must actually invoke the `explain-in-simple-language` skill and follow it —
reciting its rules from memory does not count. Not installed: plain words, one idea per sentence,
and nothing named only by a stand-in the reader hasn't seen.

Out of scope: status one-liners ("done, tests pass") and artifacts written for agents (plans,
requirements, prompts), except the questions in them addressed to the user.
