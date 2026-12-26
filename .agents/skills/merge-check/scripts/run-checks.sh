#!/usr/bin/env bash
#
# Runs the checks that a pull request needs on its merged result, those that do not depend on each
# other at the same time, and repeats a failed one on the base, the merge base and the head.
#
# Usage: run-checks.sh <folder made by prepare.sh>
# Prints one line per check: `ok <check>`, or `FAIL <check>` with who is to blame, its result on each
# commit (`missing` where the commit lacks the check) and its logs, then each skill that the PR changes
# without raising its version. For `docs` the lines that only the PR brings follow.

set -uo pipefail
# a git hook, or an alias in a linked worktree, sets GIT_DIR, which wins over `git -C`
unset $(git rev-parse --local-env-vars)

dir="$(cd "${1:?usage: run-checks.sh <folder>}" && pwd -P)" && [ -s "$dir/commits" ] ||
  { echo "not a folder that prepare.sh finished: $1" >&2; exit 1; }
value() { sed -n "s/^$1=//p" "$dir/commits"; }
base="$(value base)" head="$(value head)" merge_base="$(value merge_base)" merged="$(value merged)"
merged="${merged:-$head}"
logs="$dir/logs"
mkdir -p "$logs"
in_checks() { git -C "$dir/checks" "$@"; }

check_docs() {
  local found
  # all files, since a PR or a newer base can break a link in one that the PR does not touch; the
  # fixtures fail on purpose
  found="$({
    git ls-files 'skills/*/SKILL.md' '.agents/skills/*/SKILL.md' | sed 's#/SKILL.md$##' | tr '\n' '\0' |
      xargs -0 -n 1 -P 6 bash skills/compact-skill-creator/scripts/check-skill.sh
    git ls-files -z '*.md' | grep -zvE '^(skills|\.agents/skills)/|^test/compact-skill-creator/fixtures/' |
      xargs -0 -n 1 -P 6 bash skills/compact-docs-writer/scripts/check-doc.sh
  } 2>&1 | grep -v ': version ')"
  [ -z "$found" ] || { printf '%s\n' "$found"; return 1; }
}
check_install() { bash test/auto-update/run.sh; }
check_check-scripts() { bash test/compact-skill-creator/run.sh; }
check_sweep-scripts() { bash test/sweep-scripts/run.sh; }
check_fresh-eyes-review() { bash test/fresh-eyes-review/run.sh; }
check_merge-check() { bash test/merge-check/run.sh; }
check_cheap-model-test() { python3 -I test/cheap-model-test/run.py selfcheck; }
check_workflow-band() { claude plugin test . && claude plugin validate .; }

changed="$(in_checks diff --no-renames --name-only "$merge_base" "$head")"
removed="$(in_checks diff --no-renames --diff-filter=D --name-only "$merge_base" "$head")"
checks=(docs)
when() { grep -qE "$2" <<<"$changed" && checks+=("$1"); }
if grep -qE '^(install|install-opinionated-rules)\.sh$|^lib/|^test/auto-update/' <<<"$changed" ||
  grep -qE '^skills/[^/]+/SKILL\.md$|^rules/' <<<"$removed"; then checks+=(install); fi
when check-scripts '/check-(skill|doc)\.sh$|^test/compact-skill-creator/'
when sweep-scripts '^test/(model|quality)-sweep/.*\.(sh|py)$|^test/sweep-scripts/'
when fresh-eyes-review '^(skills/fresh-eyes-review/scripts|test/fresh-eyes-review)/'
when merge-check '^(\.agents/skills/merge-check/scripts|test/merge-check)/'
when cheap-model-test '^test/cheap-model-test/(run\.py|config\.json)$'
when workflow-band '^(workflow-band|\.claude-plugin)/'

# <commit name> <commit> <check>...: runs them there, each into its own log and result file
run_at() {
  local name="$1" at="$dir/at-$1" c
  [ -d "$at" ] || in_checks worktree add -q --detach "$at" "$2" || return 1
  shift 2
  for c in "$@"; do
    (cd "$at" && "check_$c" >"$logs/$c.$name.log" 2>&1; echo $? >"$logs/$c.$name.exit") &
  done
}
# 127: the commit does not have the script yet
result() {
  case "$(cat "$logs/$1.$2.exit")" in 0) echo ok ;; 127) echo missing ;; *) echo FAIL ;; esac
}

# <commit name>...: what `docs` reports there, without the line numbers, which move
docs_lines() {
  local name
  for name in "$@"; do sed "s#$dir/at-$name/##; s/:[0-9]*:/:/" "$logs/docs.$name.log"; done | LC_ALL=C sort
}

run_at merged "$merged" "${checks[@]}"
wait
failed=()
for c in "${checks[@]}"; do [ "$(result "$c" merged)" = ok ] && echo "ok $c" || failed+=("$c"); done
if [ ${#failed[@]} -gt 0 ]; then
  run_at base "$base" "${failed[@]}"
  run_at merge_base "$merge_base" "${failed[@]}"
  run_at head "$head" "${failed[@]}"
  wait
  # after a conflict the checks ran on the head, which can lack what the base has repaired since
  without=(base)
  [ "$merged" != "$head" ] || without+=(merge_base)
  for c in "${failed[@]}"; do
    blame='because of the PR' new=''
    if [ "$(result "$c" head)" = ok ]; then
      [ "$base" = "$merge_base" ] && blame='but not when run again' || blame='only with the PR and the newer base together'
    fi
    if [ "$c" = docs ]; then
      new="$(LC_ALL=C comm -13 <(docs_lines "${without[@]}") <(docs_lines merged))"
      [ -n "$new" ] || blame='without the PR too'
    else
      for name in "${without[@]}"; do
        case "$(result "$c" "$name")" in
          FAIL | "$(result "$c" merged)") blame='without the PR too, if the logs show the same failure' ;;
        esac
      done
    fi
    echo "FAIL $c, $blame: base $(result "$c" base), merge base $(result "$c" merge_base), head alone $(result "$c" head); logs $logs/$c.*.log"
    [ -z "$new" ] || printf '%s\n' "$new"
  done
fi

version() { in_checks show "$1:$2/SKILL.md" 2>/dev/null | sed -n 's/^ *version: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' | head -1; }
in_checks diff --name-only "$base" "$merged" -- skills .agents/skills |
  sed -nE 's#^((\.agents/)?skills/[^/]+)/.*#\1#p' | sort -u | while read -r skill; do
  old="$(version "$base" "$skill")"
  [ -n "$old" ] && [ "$old" = "$(version "$merged" "$skill")" ] && echo "version not raised: $skill ($old)"
done
exit 0
