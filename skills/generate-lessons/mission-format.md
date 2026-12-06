# `MISSION.md` format

`MISSION.md` lives at the workspace root and holds the _reason_ the learner is learning the topic.
Every teaching decision (what to teach next, which resources to surface, which exercises to design)
traces back to it.

## Template

```md
# Mission: {Topic}

## Why
{1-3 sentences. The concrete real-world goal the learner is chasing. What changes in their life or work when they have this skill? Avoid abstract framings like "to understand X"; push for the underlying outcome.}

## Success looks like
- {A specific, observable thing the learner will be able to do}
- {Another specific thing}
- {…}

## Constraints
- {Time, budget, prior commitments, learning preferences, anything that bounds the approach}

## Out of scope
- {Adjacent topics the learner explicitly does not want to chase right now, protecting the zone of proximal development}
```

## Rules

- **One mission per workspace.** Two unrelated things to learn are two workspaces.
- **Concrete over abstract.** "Run a half marathon by October" beats "get fitter"; "ship a Rust CLI
  to my team" beats "learn Rust".
- **Push back on vagueness.** A learner who cannot say why is interviewed before anything is
  written: a bad mission is worse than none. When the interview finds no goal behind their interest
  in the topic, that interest is the mission.
- **Revise when reality shifts.** When the learner's goal moves, update the file: a stale mission
  must not steer future sessions.
- **Keep it short.** A `MISSION.md` that runs past a screen has stopped being a compass and become a
  plan.
