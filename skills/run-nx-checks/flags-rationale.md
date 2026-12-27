# Why each step has its flags

- **`--configuration=production`** mirrors pipelines and surfaces production-only failures (AOT,
  budgets); a project without that configuration falls back to its default, so it is safe
  workspace-wide.
- **`--maxWorkers=1`.** `--parallel` caps concurrent *projects*; each test task still fans out to
  ~all cores internally, so without it the cores oversubscribe (CPU pegs at 100%). Pinning each
  task to one worker makes `--parallel=$cpuCount` ≈ `$cpuCount` cores. Both Vitest and Jest accept
  the flag; lint (ESLint) and build (esbuild) fail on it as an unknown option. Not in the
  single-project form: with no project-level fan-out it just serializes the one project, which may
  use all cores.
- **`--parallel` in the single-project forms.** Dropped from lint and test (one task each, no
  fan-out). Kept on typecheck and build, which fan out across the whole dependency chain: `build`
  has `dependsOn: ["^build"]` and the inferred `typecheck` `dependsOn: ["^typecheck"]`.
