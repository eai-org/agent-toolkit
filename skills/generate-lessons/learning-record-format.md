# Learning record format

Learning records live in `./learning-records/` as `0001-<dash-case-name>.md`, numbered in sequence:
the highest existing number plus one. Create the folder only when the first record is written.

They are the teaching counterpart of ADRs: they hold non-obvious lessons, key insights and stated
prior knowledge that steer future sessions. The zone of proximal development is worked out from
them.

## Template

```md
# {Short title of what was learned or established}

{1-3 sentences: what was learned (or what prior knowledge was established), and why it matters for future sessions.}
```

That is the whole format: a record can be a single paragraph. Its value is in recording _that_ this
is now known and _why_ it changes what to teach next, not in filled-out sections.

A record that turns out wrong is corrected in place.

## When to write a learning record

Write one when any of these is true, going by what the learner says or reports in the conversation:

1. **The learner demonstrated genuine understanding of something non-trivial**: not mere exposure,
   but evidence they can use the concept correctly. It sets a new floor for what to teach next.
2. **The learner disclosed prior knowledge** ("I already know X", or "nothing" when asked): record
   it, with the _depth_ claimed, so future sessions do not re-teach it.
3. **A misconception was corrected**: the learner believed something wrong and now sees why.
   High-value: it predicts stumbling blocks on related topics.
4. **The mission shifted in response to learning**: the learner found they cared about something
   other than they thought. Once they confirm, update `MISSION.md` and link the record to it
   (`../MISSION.md`).

### What does _not_ qualify

- Material that was merely covered. Coverage is not learning: wait for evidence.
- A definition the glossary page already holds: do not duplicate it. The numbered cases above still
  apply to a term in the glossary.
- Session-by-session activity logs. Learning records are not a journal: they hold decision-grade
  insights.
