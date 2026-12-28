#!/usr/bin/env bash
#
# Decides which checks of .github/workflows/harnesses.yml a pull request runs, from its changed files.
#
# Usage: git diff --name-status <base> <head> | select-checks.sh [<outputs file>]
#        git ls-files | select-checks.sh --uncovered
# Prints a table of the checks in each job, as run or skipped. The outputs file gets a line per job:
# `<job>=[<check>][<check>]` with the checks to skip, or `<job>=all` when the job has nothing to run.
# --uncovered prints the paths that no pattern below matches. A change to such a path runs everything.

set -euo pipefail

jobs='linux macos windows windows-auto-update'

# <check> <jobs> <change> <paths>. `names` is a file added, deleted, renamed or changed in type, `any`
# also a change of its text.
# The installers link the skills and rules without reading them, so only their names matter there.
# `claude plugin validate` reads the frontmatter of every skill, on any system with the same result.
triggers='
auto-update           linux,macos,windows-auto-update any   ^(install|install-opinionated-rules)\.sh$|^lib/|^test/auto-update/run\.sh$|^\.gitignore$
auto-update           linux,macos,windows-auto-update names ^skills/[^/]+/SKILL\.md$|^rules/[^/]+\.md$|^README\.md$
install-windows       windows                         any   ^(install|install-opinionated-rules)\.sh$|^lib/|^test/install-windows/
install-windows       windows                         names ^skills/[^/]+/SKILL\.md$|^rules/[^/]+\.md$
compact-skill-creator linux,macos,windows             any   ^skills/compact-(skill-creator|docs-writer)/scripts/|^test/compact-skill-creator/|^\.editorconfig$
fresh-eyes-review     linux,macos,windows             any   ^skills/fresh-eyes-review/scripts/|^test/fresh-eyes-review/
merge-check           linux,macos,windows             any   ^\.agents/skills/merge-check/scripts/|^test/merge-check/|^skills/fresh-eyes-review/scripts/folder-state\.sh$
sweep-scripts         linux,macos                     any   ^test/sweep-scripts/|^test/(model|quality)-sweep/[^/]+\.(sh|py)$
cheap-model-test      linux,macos                     any   ^test/cheap-model-test/(run\.py|config\.json)$
workflow-band         linux,macos,windows             any   ^workflow-band/|^\.claude-plugin/
workflow-band         linux                           any   ^skills/[^/]+/SKILL\.md$
skills-and-docs       linux,macos                     any   ^skills/compact-(skill-creator|docs-writer)/scripts/
'
# never skipped on linux, since a change can break a link in a file it does not touch
selected=' linux/skills-and-docs '

everything='^\.github/|^\.gitattributes$'

# paths that need none of the checks above, unless a trigger matches them too
no_check='^(README|AGENTS|CLAUDE)\.md$|^LICENSE$|^\.coderabbit\.yaml$|^openpack\.json$|^\.claude/skills$'
no_check+='|^docs/|^rules/|^(\.agents/)?skills/.*\.md$|^test/.*\.md$|^test/select-checks/'
no_check+='|^test/use-conversational-language/|^test/quality-sweep/config\.json$'

checks='' exists=' ' run_all=''
while read -r check on _; do
  [ -n "$check" ] || continue
  [[ " $checks " == *" $check "* ]] || checks+="$check "
  for job in ${on//,/ }; do exists+="$job/$check "; done
done <<<"$triggers"

# <path> <names or text>: selects the checks that this change needs, fails when no pattern matches it
select_for() {
  local check on change paths job covered=1
  if [[ $1 =~ $everything ]]; then
    run_all="\`$1\` changed"
    return 0
  fi
  [[ ! $1 =~ $no_check ]] || covered=0
  while read -r check on change paths; do
    [ -n "$check" ] && [[ $1 =~ $paths ]] || continue
    covered=0
    [ "$change" = any ] || [ "$2" = names ] || continue
    for job in ${on//,/ }; do selected+="$job/$check "; done
  done <<<"$triggers"
  return "$covered"
}

# <job> <check>
state() {
  if [[ $exists != *" $1/$2 "* ]]; then
    echo -
  elif [ -n "$run_all" ] || [[ $selected == *" $1/$2 "* ]]; then
    echo run
  else
    echo skipped
  fi
}

case "${1:-}" in
  --uncovered)
    while IFS= read -r path || [ -n "$path" ]; do select_for "$path" text || printf '%s\n' "$path"; done
    exit 0
    ;;
  -*) echo "unknown option: $1" >&2 && exit 2 ;;
esac

changes=0
while IFS=$'\t' read -r status path new_path || [ -n "$status" ]; do
  [[ $status =~ ^[A-Z][0-9]*$ ]] && [ -n "$path" ] ||
    { echo "not a line of git diff --name-status: $status $path" >&2; exit 1; }
  changes=$((changes + 1))
  case "$status" in M*) change=text ;; *) change=names ;; esac
  for path in "$path" ${new_path:+"$new_path"}; do
    select_for "$path" "$change" || run_all="no pattern in select-checks.sh matches \`$path\`"
  done
done
[ "$changes" -gt 0 ] || run_all='the list of changed files is empty'

[ -z "$run_all" ] || printf 'Everything runs: %s.\n\n' "$run_all"
row() { printf '| %-21s | %-7s | %-7s | %-7s | %-19s |\n' "$@"; }
# shellcheck disable=SC2086
row check $jobs
row --- --- --- --- ---
for check in $checks; do
  cells=()
  for job in $jobs; do cells+=("$(state "$job" "$check")"); done
  row "$check" "${cells[@]}"
done

[ $# -gt 0 ] || exit 0
for job in $jobs; do
  skip='' runs=''
  for check in $checks; do
    case "$(state "$job" "$check")" in run) runs=1 ;; skipped) skip+="[$check]" ;; esac
  done
  [ -n "$runs" ] || skip=all
  echo "$job=$skip"
done >>"$1"
