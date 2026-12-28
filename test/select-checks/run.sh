#!/usr/bin/env bash
#
# Harness for .github/scripts/select-checks.sh, which decides what a pull request runs in CI. Every
# case feeds it a list of changed files; it passes when its last command does.
#
# Usage:
#   bash test/select-checks/run.sh [case ...]
#
# Exits non-zero if any case failed.

set -u
unset CDPATH

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
SELECT="$REPO/.github/scripts/select-checks.sh"
WORKFLOW="$REPO/.github/workflows/harnesses.yml"
# a git hook passes these on
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
RUNS="$(mktemp -d "${TMPDIR:-/tmp}/select-checks.XXXXXX")" || exit 1
trap 'rm -rf "${RUNS:?}"' EXIT

UNIX='linux macos'
ALL_THREE='linux macos windows'
INSTALLERS="auto-update: linux macos windows-auto-update
install-windows: windows"

# <changes, with spaces for tabs>: the table and the outputs file
choose() { tr ' ' '\t' <<<"$1" | bash "$SELECT" outputs >table; }

# the filtered checks that run, `<check>: <job>...` per line
running() {
  awk -F ' *[|] *' '
    $2 == "check" { for (i = 3; i < NF; i++) job[i] = $i; next }
    { jobs = ""
      for (i = 3; i < NF; i++) if ($i == "run" && !($2 == "skills-and-docs" && job[i] == "linux")) jobs = jobs " " job[i]
      if (jobs != "") print $2 ":" jobs }' table
}

# <changes> [<what runs>]: also a job is left out exactly when nothing runs in it
expect() {
  local job
  choose "$1" || return 1
  if [ "$(running)" != "${2:-}" ]; then
    printf 'changed:\n%s\nexpected:\n%s\nruns:\n%s\n' "$1" "${2:-}" "$(running)"
    return 1
  fi
  for job in macos windows windows-auto-update; do
    if running | grep -qE " $job( |\$)"; then ! grep -qx "$job=all" outputs; else grep -qx "$job=all" outputs; fi ||
      { echo "wrong output for $job:"; cat outputs; return 1; }
  done
  rm outputs
}

expect_everything() {
  expect "$1" "auto-update: linux macos windows-auto-update
install-windows: windows
compact-skill-creator: $ALL_THREE
fresh-eyes-review: $ALL_THREE
merge-check: $ALL_THREE
sweep-scripts: $UNIX
cheap-model-test: $UNIX
workflow-band: $ALL_THREE
skills-and-docs: macos" && grep -q '^Everything runs: ' table
}

case_skill_text() { expect 'M skills/refine-ticket/SKILL.md' 'workflow-band: linux'; }
case_skill_added() { expect 'A skills/new-skill/SKILL.md' "$INSTALLERS
workflow-band: linux"; }
case_skill_deleted() { expect 'D skills/grill-me/SKILL.md' "$INSTALLERS
workflow-band: linux"; }
case_skill_renamed() { expect 'R095 skills/handover/SKILL.md skills/hand-over/SKILL.md' "$INSTALLERS
workflow-band: linux"; }
case_skill_other_file() { expect 'A skills/fetch-ticket/new-reference.md'; }
case_skill_new_script() {
  expect_everything 'A skills/fetch-ticket/scripts/get.sh' && expect_everything 'A .agents/skills/model-sweep/get.sh'
}

case_docs_only() { expect 'M docs/importance.md' && expect 'M README.md' && expect 'M test/auto-update/README.md'; }
case_readme_deleted() { expect 'D README.md' 'auto-update: linux macos windows-auto-update'; }
case_rule_text() { expect 'M rules/plans-directory.md'; }
case_rule_deleted() { expect 'D rules/plans-directory.md' "$INSTALLERS"; }
case_rule_becomes_link() { expect 'T rules/plans-directory.md' "$INSTALLERS"; }

case_script_renamed() {
  expect 'R100 skills/fresh-eyes-review/scripts/folder-state.sh docs/folder-state.sh' "fresh-eyes-review: $ALL_THREE
merge-check: $ALL_THREE"
}
case_script_of_two_harnesses() {
  expect 'M skills/fresh-eyes-review/scripts/folder-state.sh' "fresh-eyes-review: $ALL_THREE
merge-check: $ALL_THREE"
}
case_check_scripts() {
  local script
  for script in skills/compact-docs-writer/scripts/check-doc.sh skills/compact-skill-creator/scripts/check-skill.sh; do
    expect "M $script" "compact-skill-creator: $ALL_THREE
skills-and-docs: macos" || return 1
  done
}
case_merge_check_script() { expect 'M .agents/skills/merge-check/scripts/prepare.sh' "merge-check: $ALL_THREE"; }
case_fixture_text() { expect 'M test/compact-skill-creator/fixtures/clean/SKILL.md' "compact-skill-creator: $ALL_THREE"; }
case_installers() {
  expect 'M install.sh' "$INSTALLERS" && expect 'M install-opinionated-rules.sh' "$INSTALLERS" &&
    expect 'M lib/install-utils.sh' "$INSTALLERS"
}
case_workflow_band() { expect 'M workflow-band/src/runs.ts' "workflow-band: $ALL_THREE"; }
case_sweep_scripts() { expect 'M test/sweep-scripts/run.sh' "sweep-scripts: $UNIX" && expect 'M test/quality-sweep/config.json'; }
case_cheap_model_test() { expect 'M test/cheap-model-test/config.json' "cheap-model-test: $UNIX"; }
case_several_files() {
  expect 'M test/merge-check/run.sh
M docs/importance.md' "merge-check: $ALL_THREE" &&
    expect 'M docs/importance.md
M test/merge-check/run.sh
M workflow-band/src/runs.ts' "merge-check: $ALL_THREE
workflow-band: $ALL_THREE"
}

case_everything() {
  expect_everything 'M .github/workflows/harnesses.yml' && expect_everything 'M .github/scripts/select-checks.sh' &&
    expect_everything 'M .gitattributes' && expect_everything 'A new-folder/tool.py' &&
    expect_everything 'M docs/importance.md
D new-folder/tool.py' && expect_everything 'M .gitattributes
M docs/importance.md' && expect_everything 'R100 new-folder/tool.py docs/tool.md'
}
case_empty_list() { bash "$SELECT" outputs </dev/null >table && grep -q '^Everything runs: ' table && ! grep -q '=.' outputs; }

case_outputs() {
  cat >expected <<'OUTPUTS'
linux=[auto-update][compact-skill-creator][fresh-eyes-review][merge-check][sweep-scripts][cheap-model-test]
macos=all
windows=all
windows-auto-update=all
OUTPUTS
  choose 'M skills/refine-ticket/SKILL.md' && diff expected outputs
}

# a workflow that gets no outputs runs everything
case_unreadable_list() {
  ! choose 'M docs/importance.md
not-a-change' && [ ! -e outputs ]
}

case_no_newline_at_the_end() {
  printf 'M\tdocs/importance.md\nM\tlib/install-utils.sh' | bash "$SELECT" outputs >table && [ "$(running)" = "$INSTALLERS" ]
}

case_every_file_is_covered() {
  git -C "$REPO" ls-files >files && [ -s files ] && bash "$SELECT" --uncovered <files >uncovered || return 1
  sed 's/^/add a pattern to select-checks.sh for /' uncovered
  [ ! -s uncovered ] && [ "$(echo new-folder/tool.py | bash "$SELECT" --uncovered)" = new-folder/tool.py ]
}

# once a file has moved, the trigger for its old path never starts the check again
case_every_trigger_matches_a_file() {
  local pattern count=0
  git -C "$REPO" ls-files >files
  while IFS= read -r pattern; do
    count=$((count + 1))
    grep -qE -- "$pattern" files || { echo "matches no file: $pattern"; return 1; }
  done < <(sed -n "/^triggers='/,/^'/p" "$SELECT" | awk 'NF == 4 { gsub(/[|]\^/, "\n^", $4); print $4 }')
  [ "$count" -gt 20 ]
}

# a step whose name or job is not in the table never starts its job, and a job that reads no output, or
# that of another job, runs or is skipped at the wrong time; macos has the steps of linux
case_workflow_matches_the_table() {
  choose 'M docs/importance.md' || return 1
  awk -F ' *[|] *' '
    $2 == "check" { for (i = 3; i < NF; i++) { job[i] = $i; print $i " gets " $i; print $i " reads " $i } next }
    $2 != "---" { for (i = 3; i < NF; i++) if ($i != "-") print job[i] "/" $2 }' table |
    grep -v '^windows-auto-update/' | sort >expected
  awk '
    /^  [a-z0-9-]+:$/ { job = $1; sub(/(-[0-9])?:$/, "", job) }
    / steps\.select\.outputs\./ { name = $0; sub(/.*outputs\./, "", name); sub(/ .*/, "", name); sub(/:$/, "", $1); print $1 " gets " name }
    / needs\.select\.outputs\./ { name = $0; sub(/.*outputs\./, "", name); sub(/ .*/, "", name); print job " reads " name }
    /env\.SKIPPED, / { name = $0; sub(/.*\[/, "", name); sub(/\].*/, "", name); print job "/" name; if (job == "linux") print "macos/" name }
  ' "$WORKFLOW" | sort -u >actual
  diff expected actual
}

fail=0
# shellcheck disable=SC2068
for c in ${@:-$(declare -F | sed -n 's/^declare -f case_//p')}; do
  mkdir "$RUNS/$c"
  if (cd "$RUNS/$c" && "case_$c") >"$RUNS/$c.log" 2>&1; then
    echo "PASS $c"
  else
    echo "FAIL $c"
    sed 's/^/  /' "$RUNS/$c.log"
    fail=1
  fi
done
exit "$fail"
