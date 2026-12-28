#!/usr/bin/env bash
#
# Harness for prepare.sh, run-checks.sh and missing-findings.sh of .agents/skills/merge-check/scripts/.
# Every case builds its own throwaway GitHub: a repo with stub check scripts that report each line
# with BAD in it, and a stub gh. No case reaches the network; a case passes when its last command does.
#
# Usage:
#   bash test/merge-check/run.sh [case ...]
#
# Exits non-zero if any case failed.

set -u
unset CDPATH

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.agents/skills/merge-check/scripts" && pwd -P)"
# a git hook passes these on, and they would point the cases at the real repo
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
RUNS="$(mktemp -d "${TMPDIR:-/tmp}/merge-check.XXXXXX")" || exit 1
RUNS="$(cd "$RUNS" && pwd -P)"
trap 'rm -rf "${RUNS:?}"' EXIT
export GIT_CEILING_DIRECTORIES="$RUNS" GIT_CONFIG_NOSYSTEM=1

skill() { mkdir -p "skills/$1" && printf -- '---\nmetadata:\n  version: "%s"\n---\n%s\n' "$2" "$3" >"skills/$1/SKILL.md"; }
save() { git add -A && git commit -qm "$1"; }

# a repo with `main`, in the current folder; the case then commits on `main` and on `pr`
new_github() {
  export GIT_CONFIG_GLOBAL="$PWD/gitconfig" PATH="$PWD/bin:$PATH"
  git config --global user.name t && git config --global user.email t@example.invalid
  git config --global init.defaultBranch main
  git config --global "url.$PWD/github.insteadOf" https://github.com/eai-org/agent-toolkit.git
  mkdir bin && printf '#!/bin/sh\n[ "$2" != list ] || exec cat "%s/prs.json"\nsed "s/HEAD_SHA/$(git -C "%s/github" rev-parse pr)/" "%s/pr.json"\n' \
    "$PWD" "$PWD" "$PWD" >bin/gh && echo '[]' >prs.json
  printf '{"baseRefName": "main", "headRefName": "pr", "headRefOid": "HEAD_SHA"}\n' >pr.json
  chmod +x bin/gh
  git init -q github && cd github || exit 1
  skill a 1.0 text && mkdir -p skills/compact-skill-creator/scripts skills/compact-docs-writer/scripts test/fresh-eyes-review
  printf '! grep -Hn BAD "$1/SKILL.md"\n' >skills/compact-skill-creator/scripts/check-skill.sh
  printf '! grep -Hn BAD "$1"\n' >skills/compact-docs-writer/scripts/check-doc.sh
  echo 'exit 0' >test/fresh-eyes-review/run.sh
  echo text >README.md && save one && git switch -qc pr || exit 1
}
prepare() { git update-ref refs/pull/7/head pr && "$SCRIPTS/prepare.sh" 7 ../out; }
checks() { "$SCRIPTS/run-checks.sh" ../out; }

case_merged_with_newer_main() {
  new_github && mkdir ../out && echo pr >pr.txt && save pr && git switch -q main && echo main >main.txt && save main && prepare &&
    [ -f ../out/checks/pr.txt ] && [ -f ../out/checks/main.txt ] && [ ! -e ../out/review/main.txt ] &&
    [ "$(git -C ../out/review rev-parse HEAD)" = "$(git rev-parse pr)" ] && ! git -C ../out/review push -q origin HEAD:refs/heads/x && [ "$(checks)" = 'ok docs' ]
}

case_conflict() {
  new_github && echo pr >README.md && save pr && git switch -q main && echo main >README.md && save main &&
    prepare | grep -qx 'conflict=README.md ' && grep -qx pr ../out/checks/README.md && [ "$(checks)" = 'ok docs' ]
}

# the base's own bad line is not blamed on the PR
case_docs() {
  new_github && git switch -q main && echo 'BAD on main' >>README.md && save main && git switch -q pr &&
    echo 'BAD in the PR' >new.md && skill a 1.1 'BAD skill' && save pr && prepare && checks >../result; cat ../result
  grep -q '^FAIL docs, because of the PR: base FAIL, merge base ok, head alone FAIL' ../result &&
    grep -q '^new.md:BAD in the PR' ../result && grep -q '^skills/a/SKILL.md:BAD skill' ../result &&
    ! grep -q 'BAD on main' ../result
}

# a line that main has too, once more
case_docs_same_line_twice() {
  new_github && echo BAD >>README.md && save bad && git update-ref refs/heads/main pr && echo BAD >>README.md && save pr &&
    prepare && checks >../result; cat ../result
  grep -q '^FAIL docs, because of the PR' ../result && [ "$(grep -c '^README.md:BAD' ../result)" = 1 ]
}

case_tool_missing() {
  new_github && echo 'exit 127' >test/fresh-eyes-review/run.sh && save none && git update-ref refs/heads/main pr &&
    echo x >test/fresh-eyes-review/x && save pr && prepare && checks >../result; cat ../result
  grep -q '^NOT RUN fresh-eyes-review' ../result
}

case_check_deleted() {
  new_github && git rm -q test/fresh-eyes-review/run.sh && save none && prepare && checks >../result; cat ../result
  grep -q '^none fresh-eyes-review' ../result && ! grep -q FAIL ../result
}

case_no_checkout() {
  new_github && echo BAD >new.md && save pr && prepare && touch ../out/at-merged && ! checks >../result && [ ! -s ../result ] &&
    rm ../out/at-merged && touch ../out/at-base && ! checks >../result && [ ! -s ../result ]
}

case_fails_once() {
  new_github && printf '[ -e "%s/ran" ] || { touch "%s/ran"; exit 1; }\n' "$PWD" "$PWD" >test/fresh-eyes-review/run.sh && save pr &&
    git switch -q main && echo main >main.txt && save main && prepare && checks >../result; cat ../result
  grep -q '^ok fresh-eyes-review, but only at the second try' ../result && ! grep -q FAIL ../result
}

# main has not moved, so a check that passes on the head alone cannot be its fault
case_not_with_newer_main() {
  new_github && echo 'case "$PWD" in *merged | *again) exit 1 ;; esac' >test/fresh-eyes-review/run.sh && save pr && prepare && checks >../result
  cat ../result
  grep -q '^FAIL fresh-eyes-review, because of the PR.*head alone ok' ../result
}

case_only_with_newer_main() {
  new_github && echo x >test/fresh-eyes-review/x && save pr && git switch -q main &&
    echo '[ ! -e test/fresh-eyes-review/x ]' >test/fresh-eyes-review/run.sh && save main && prepare && checks >../result
  cat ../result
  grep -q '^FAIL fresh-eyes-review, only with the PR and the newer base together: base ok, merge base ok, head alone ok' ../result
}

case_new_check_fails() {
  new_github && git rm -q test/fresh-eyes-review/run.sh && save none && git update-ref refs/heads/main pr &&
    mkdir -p test/fresh-eyes-review && echo 'exit 1' >test/fresh-eyes-review/run.sh && save pr && prepare && checks >../result
  cat ../result
  grep -q '^FAIL fresh-eyes-review, because of the PR: base missing, merge base missing, head alone FAIL' ../result
}

# main repairs a check, and the PR breaks it again
case_repaired_on_main() {
  new_github && echo 'exit 1' >test/fresh-eyes-review/run.sh && save bad && git update-ref refs/heads/main pr &&
    echo x >test/fresh-eyes-review/x && save pr && git switch -q main &&
    echo '[ ! -e test/fresh-eyes-review/x ]' >test/fresh-eyes-review/run.sh && save main && prepare && checks >../result
  cat ../result
  grep -q '^FAIL fresh-eyes-review, because of the PR: base ok, merge base FAIL, head alone FAIL' ../result
}

# not the PR's fault: main fails too, or repaired it since but conflicts with the PR
case_fails_without_the_pr() {
  new_github && echo 'exit 1' >test/fresh-eyes-review/run.sh && echo 'BAD before' >old.md && save bad && git update-ref refs/heads/main pr &&
    echo x >test/fresh-eyes-review/x && echo pr >README.md && save pr && git switch -q main && prepare && checks >../result
  cat ../result
  grep -q '^FAIL fresh-eyes-review, without the PR too, if the logs' ../result && grep -q '^FAIL docs, without the PR too: ' ../result &&
    echo 'exit 0' >test/fresh-eyes-review/run.sh && git rm -q old.md && echo main >README.md && save repaired &&
    "$SCRIPTS/prepare.sh" 7 ../out2 && "$SCRIPTS/run-checks.sh" ../out2 >../result2
  cat ../result2
  grep -q '^FAIL fresh-eyes-review, without the PR too, if the logs.*base ok' ../result2 && grep -q '^FAIL docs, without the PR too: base ok' ../result2
}

# a conflict: the PR repeats a line that main has always had, and main changed a skill without raising it
case_docs_and_versions_after_conflict() {
  new_github && echo BAD >old.md && save bad && git update-ref refs/heads/main pr && echo BAD >>old.md && echo pr >README.md && save pr &&
    git switch -q main && echo main >README.md && skill a 1.0 changed && save main && prepare && checks >../result; cat ../result
  grep -q '^FAIL docs, because of the PR' ../result && [ "$(grep -c '^old.md:BAD' ../result)" = 1 ] && ! grep -q '^version' ../result
}

case_no_folder() { ! "$SCRIPTS/run-checks.sh" ./none && mkdir empty && ! "$SCRIPTS/run-checks.sh" ./empty && [ -z "$(ls -A empty)" ]; }

case_versions() {
  new_github && skill a 1.0 changed && skill new 0.1 text && save pr && git switch -q main && prepare &&
    [ "$(checks | tail -n +2)" = 'version not raised: skills/a (1.0)' ]
}

case_fix_not_pushed() {
  new_github && echo pr >pr.txt && save pr && git clone -q -b pr . ../fix && (cd ../fix && echo fixed >pr.txt && save fix) &&
    git switch -q main && git update-ref refs/pull/7/head pr && "$SCRIPTS/prepare.sh" 7 ../out ../fix &&
    grep -qx fixed ../out/checks/pr.txt && grep -qx fixed ../out/review/pr.txt && [ "$(checks)" = 'ok docs' ]
}

case_git_dir_set() {
  new_github && echo pr >pr.txt && save pr && git update-ref refs/pull/7/head pr && git init -q ../mine && export GIT_DIR="${PWD%/*}/mine/.git" &&
    "$SCRIPTS/prepare.sh" 7 ../out && [ "$(checks)" = 'ok docs' ] && [ -z "$(git config --local core.hooksPath)" ] && [ -z "$(git for-each-ref)" ]
}

case_missing_findings() {
  echo '{"number":2}' >pr.json && echo '## #2 new' >results.md && "$SCRIPTS/missing-findings.sh" . results.md || return 1
  "$SCRIPTS/missing-findings.sh" ./none results.md && return 1
  mkdir reports && echo '# none' >reports/R1.md && "$SCRIPTS/missing-findings.sh" . results.md || return 1
  printf '### Finding **R1.1** on Python3.11\n### R1.10 b\n' >reports/R1.md && printf '## R2a.1\ntext R9.9\n' >reports/R2a.md &&
    printf '### B.1\n' >reports/B.md && printf '### B2.1\n' >reports/B2.md &&
    printf '## #1 old\nR1.1 R2a.1\n## #2 old\nR1.1\n## #2 new\nFound by R1.10, B.1.\n## #20 other\nR1.1\n' >results.md || return 1
  [ "$("$SCRIPTS/missing-findings.sh" . results.md)" = "$(printf 'B2.1\nR1.1\nR2a.1')" ] &&
    printf '## #2 newer\nR1.10, B.1, B2.1. Disproved: R1.1, R2a.1\n## #1 other\n' >>results.md && "$SCRIPTS/missing-findings.sh" . results.md
}

case_versions_raised() { new_github && skill a 1.1 changed && save pr && prepare && [ "$(checks)" = 'ok docs' ]; }

# the user's clone of that GitHub, in the current folder: on `main`, and `b` with one commit only on GitHub
new_clone() {
  new_github && git switch -q main && git switch -qc b && echo b >b.txt && save 'why b' && git switch -q main &&
    git clone -q . ../mine || return 1
  cd ../mine || return 1
}
prepare_branch() { "$SCRIPTS/prepare.sh" "$1" ../out "${@:2}"; }
has() { grep -qxF -- "$1" ../out/commits || { echo "no line: $1"; return 1; }; }

case_branch_on_github() {
  new_clone && git branch -q b origin/main && prepare_branch b && has target=b && has base_name=main && has "head=$(git rev-parse origin/b)" &&
    has unpushed= && has uncommitted= && [ -f ../out/review/b.txt ] && [ "$(checks)" = 'ok docs' ] &&
    [ "$(python3 -Ic 'import json; pr = json.load(open("../out/pr.json")); print(pr["number"], pr["body"].strip())')" = 'None why b' ]
}

case_branch_with_unpushed_commit() {
  local state="$SCRIPTS/../../../../skills/fresh-eyes-review/scripts/folder-state.sh"
  new_clone && git switch -q b && echo new >new.txt && save new && git switch -q main && "$state" . >../before && prepare_branch b &&
    "$state" . >../after && cmp ../before ../after && has "head=$(git rev-parse b)" && has "unpushed=$(git rev-parse b) " &&
    [ -f ../out/review/new.txt ] && [ -f ../out/checks/new.txt ]
}

case_branch_never_pushed() {
  new_clone && git switch -qc docs/new && echo new >new.txt && save new && git switch -q main && prepare_branch docs/new &&
    has target=docs/new && has "head=$(git rev-parse docs/new)" && has "unpushed=$(git rev-parse docs/new) " && [ -f ../out/review/new.txt ] &&
    cd .. && ! "$SCRIPTS/prepare.sh" b out2
}

case_branch_in_worktree() {
  new_clone && git config status.showUntrackedFiles no && git worktree add -q ../tree b && echo new >../tree/new.txt &&
    prepare_branch b && has "uncommitted=$(git -C ../tree rev-parse --show-toplevel)" &&
    has "head=$(git rev-parse origin/b)" && has unpushed= && [ ! -e ../out/review/new.txt ] &&
    echo broken >.git/worktrees/tree/index && rm -rf ../out && ! prepare_branch b &&
    rm -rf ../out ../tree && prepare_branch b && has uncommitted=
}

case_branch_with_pr() {
  new_clone && git -C ../github update-ref refs/heads/pr b && git -C ../github update-ref refs/pull/7/head b &&
    sed -i.bak 's/"headRefName": "pr"/"headRefName": "b"/' ../pr.json && git switch -q b && echo new >new.txt && save new &&
    echo '[{"number": 8, "state": "OPEN", "isCrossRepository": true}, {"number": 7, "state": "OPEN", "isCrossRepository": false}]' >../prs.json &&
    prepare_branch b && has 'target=#7' && has "head=$(git rev-parse origin/b)" && has "unpushed=$(git rev-parse b) " && [ ! -e ../out/review/new.txt ] &&
    git push -q origin b:elsewhere && rm -rf ../out && prepare_branch b && has "unpushed=$(git rev-parse b) " &&
    rm -rf ../out && echo '[]' >../prs.json && prepare_branch '#7' && has 'target=#7' || return 1
  for pr in '"OPEN", "isCrossRepository": true' '"CLOSED", "isCrossRepository": false'; do
    rm -rf ../out && echo "[{\"number\": 7, \"state\": $pr}]" >../prs.json && prepare_branch b && has target=b && has "head=$(git rev-parse b)" || return 1
  done
}

skips() {
  local said status=0
  rm -rf ../out && said="$(prepare_branch "$1")" || status=$?
  echo "$status $said" && [ "$status $said" = "3 skip $1: $2" ]
}
case_branch_skipped() {
  new_clone && echo x >x.txt && save x && skips main 'it is the default branch' && skips none 'no such branch, neither local nor on GitHub' &&
    git branch -q same origin/main && skips same 'it has no commit that main lacks' &&
    git worktree add -q ../same same && echo y >../same/y && skips same "it has no commit that main lacks; uncommitted changes in $(git -C ../same rev-parse --show-toplevel)" &&
    git switch -qc empty origin/main && echo z >z && save z && git rm -q z && save gone && skips empty 'it changes nothing that main lacks' &&
    git switch -q b && git commit -q --amend -m other && skips b 'the local branch and the one on GitHub each have a commit that the other lacks'
}

case_branch_merged() {
  new_clone && git switch -q b && git -C ../github update-ref refs/pull/7/head b && git -C ../github branch -qD b &&
    echo '[{"number": 7, "state": "MERGED", "isCrossRepository": false}]' >../prs.json && skips b 'merged as PR #7' &&
    echo new >new.txt && save new && rm -rf ../out && prepare_branch b && has target=b && has "head=$(git rev-parse b)" &&
    git switch -q main && git branch -qD b && skips b 'merged as PR #7'
}

case_branch_of_someone_else() {
  new_clone && git switch -qc theirs && echo x >x.txt && git add x.txt && git -c user.email=them@example.invalid commit -qm x &&
    git switch -q main && skips theirs 'it has commits by others: them@example.invalid. If they are yours, open a PR and check that'
}

case_branch_commit_pushed_elsewhere() {
  new_clone && git switch -q b && echo new >new.txt && save new && git push -q origin b:c && git switch -q main && prepare_branch b &&
    has "head=$(git rev-parse b)" && has "unpushed=$(git rev-parse b) " && git branch -q copy origin/c && rm -rf ../out &&
    prepare_branch copy && has "head=$(git rev-parse b)" && has "unpushed=$(git rev-parse b) $(git rev-parse origin/b) "
}

case_branch_pushed_under_another_name() {
  new_clone && git switch -q b && git branch -m renamed && git -C ../github update-ref refs/pull/7/head b &&
    printf '#!/bin/sh\n[ "$6" != b ] && echo "[]" || cat "%s"\n' "$PWD/../prs.json" >../bin/gh &&
    echo '[{"number": 7, "state": "OPEN", "isCrossRepository": false}]' >../prs.json &&
    skips renamed 'it tracks origin/b, which has PR #7. To check that PR, push there and run /merge-check 7. A follow-up of its own is checked after git branch --unset-upstream renamed' &&
    git branch -q --unset-upstream renamed && rm -rf ../out && prepare_branch renamed && has target=renamed &&
    git branch -q --set-upstream-to=origin/b renamed && sed -i.bak 's/OPEN/MERGED/' ../prs.json && skips renamed 'merged as PR #7'
}

case_branch_body_without_merges() {
  new_clone && git switch -qc new && echo new >new.txt && save 'why new' && git -C ../github commit -q --allow-empty -m later &&
    git fetch -q && git merge -q --no-edit origin/main && prepare_branch new &&
    [ "$(python3 -Ic 'import json; print(json.load(open("../out/pr.json"))["body"].strip())')" = 'why new' ]
}

case_branch_fix_not_pushed() {
  new_clone && git switch -qc new && echo new >new.txt && save new && git clone -q . ../fix && (cd ../fix && echo fixed >new.txt && save fix) &&
    prepare_branch new ../fix && has target=new && has "head=$(git -C ../fix rev-parse HEAD)" && has unpushed= && has uncommitted= &&
    grep -qx fixed ../out/checks/new.txt && grep -qx fixed ../out/review/new.txt
}

case_missing_findings_of_branch() {
  echo '{"number": null, "headRefName": "docs/b"}' >pr.json && mkdir reports && printf '### R1.1\n### R1.2\n### R1.3\n### R1.4\n' >reports/R1.md &&
    printf '## `docs/b` old\nR1.1\n## `docs/b` new\nR1.2\n## `docs/b2` other\nR1.3\n## #2 other\nR1.4\n' >results.md &&
    [ "$("$SCRIPTS/missing-findings.sh" . results.md)" = "$(printf 'R1.1\nR1.3\nR1.4')" ]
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
