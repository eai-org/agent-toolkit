#!/usr/bin/env bash
#
# Harness for the scripts of the model sweep and the quality sweep:
# test/model-sweep/worktrees.sh and collect.py, test/quality-sweep/merge-order.sh and
# records.py, and the selfcheck of test/quality-sweep/articles.py.
#
# Usage:
#   bash test/sweep-scripts/run.sh [case ...]
#
# Every case builds its own throwaway repo under test/sweep-scripts/runs/<timestamp>/<case>/
# and leaves it there to inspect, with every command it ran in <case>/log. A case named
# model_* or quality_* runs the same steps with a sweep- or a quality-sweep- prefix. A stub gh
# in each case's bin/ comes first on PATH: it answers from the case's gh-prs file and logs its
# calls, so no case reaches the real gh or the network. The scripts run under the bash that
# runs the harness.
# Exits non-zero if any case failed.

set -u

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "${HARNESS_DIR}/../.." && pwd -P)"
WORKTREES="${REPO_ROOT}/test/model-sweep/worktrees.sh"
COLLECT="${REPO_ROOT}/test/model-sweep/collect.py"
MERGE_ORDER="${REPO_ROOT}/test/quality-sweep/merge-order.sh"
RECORDS="${REPO_ROOT}/test/quality-sweep/records.py"
ARTICLES="${REPO_ROOT}/test/quality-sweep/articles.py"
RECORDS_SWEEP="quality-sweep-20260102-0304"
FIXTURES="${HARNESS_DIR}/fixtures"
RUNS="${HARNESS_DIR}/runs/$(date +%Y%m%d-%H%M%S)"
PYTHON="$(command -v python3 2>/dev/null || true)"
BASE_PATH="$PATH"

# Without a ceiling, a git command in a folder that failed to become a repo walks up and hits
# the toolkit's own checkout. A GIT_DIR left in the environment would send every command there.
export GIT_CEILING_DIRECTORIES="$RUNS"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY
unset GIT_ALTERNATE_OBJECT_DIRECTORIES
# the developer's own git settings stay out of the cases
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME="Toolkit Harness"
export GIT_AUTHOR_EMAIL="harness@example.invalid"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

die() {
  echo "harness: $*" >&2
  exit 2
}

CASE=""
CASE_ROOT=""
REPO=""
TREES=""
BASE=""
FROM=""
COPY=""
LISTS=""
KIND=""
PREFIX=""
RUN_LOGS=""
OTHER_PREFIX=""
OTHER_RUN_LOGS=""
OUT=""
ERR=""
RC=0
CASE_FAILS=0
TOTAL_FAILS=0
RAN=0

# --- assertions ------------------------------------------------------------

fail() {
  echo "    FAIL: $*"
  CASE_FAILS=$((CASE_FAILS + 1))
}

assert_eq() {
  [ "$2" = "$3" ] && return 0
  fail "$1: expected [$2], got [$3]"
}

assert_exit() {
  [ "$RC" -eq "$1" ] && return 0
  fail "exit code: expected $1, got $RC with stdout [$OUT] and stderr [$ERR]"
}

assert_out() {
  assert_eq "stdout" "$1" "$OUT"
}

# stdout holds exactly this line.
assert_line() {
  grep -qxF -- "$1" <<<"$OUT" && return 0
  fail "no line [$1] in stdout [$OUT]"
}

assert_not_contains() {
  case "$OUT" in *"$1"*) fail "stdout [$OUT] should not contain [$1]" ;; esac
  return 0
}

# stderr holds exactly this line. Other lines may stand beside it: git writes there too.
assert_err() {
  grep -qxF -- "$1" <<<"$ERR" && return 0
  fail "no line [$1] in stderr [$ERR]"
}

assert_err_contains() {
  case "$ERR" in *"$1"*) return 0 ;; esac
  fail "stderr [$ERR] does not contain [$1]"
}

# The same lines, in any order: git does not promise the order it lists worktrees in.
assert_same_lines() {
  assert_eq "$1" "$(sort <<<"$2")" "$(sort <<<"$3")"
}

assert_branch() {
  git -C "$REPO" show-ref --verify --quiet "refs/heads/$1" || fail "the branch $1 is gone"
}

assert_no_branch() {
  if git -C "$REPO" show-ref --verify --quiet "refs/heads/$1"; then
    fail "the branch $1 should not exist"
  fi
}

registered() {
  git -C "$REPO" worktree list --porcelain | grep -qxF -- "worktree $1"
}

assert_worktree() {
  registered "$1" && [ -d "$1" ] || fail "the worktree $1 is gone"
}

assert_no_worktree() {
  if registered "$1" || [ -e "$1" ]; then fail "the worktree $1 should not exist"; fi
}

# --- helpers ---------------------------------------------------------------

is_repo_root() {
  [ "$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" = "$1" ]
}

# Every git write of the harness goes through here. It stops the harness when $1 is not the
# root of a repo or worktree under runs/, or when the command fails.
tgit() {
  local dir="$1"
  shift
  case "$dir" in
    "$RUNS"/?*) ;;
    *) die "refusing to run git outside the run dir: $dir" ;;
  esac
  is_repo_root "$dir" || die "not the root of a throwaway repo: $dir"
  git -C "$dir" "$@" || die "git $* failed in $dir"
}

# Runs a command in folder $1. Leaves its stdout in OUT, its stderr in ERR and its exit code
# in RC.
run_in() {
  local dir="$1"
  shift
  case "$dir" in
    "$RUNS"/?*) ;;
    *) die "refusing to run a script outside the run dir: $dir" ;;
  esac
  OUT="$(cd "$dir" && "$@" 2>"${CASE_ROOT}/stderr")"
  RC=$?
  ERR="$(cat "${CASE_ROOT}/stderr")"
  printf '$ %s\n  (in %s)\n%s\n[stderr]\n%s\n[exit %s]\n\n' "$*" "$dir" "$OUT" "$ERR" "$RC" \
    >>"${CASE_ROOT}/log"
}

worktrees() {
  run_in "${FROM:-$REPO}" "$BASH" "$WORKTREES" "$@"
}

# merge-order.sh must leave its temporary folder empty.
merge_order() {
  run_in "${FROM:-$REPO}" env TMPDIR="${CASE_ROOT}/tmp" "$BASH" "$MERGE_ORDER" "$@"
  [ -z "$(ls -A "${CASE_ROOT}/tmp")" ] || fail "merge-order.sh left files in its temporary folder"
}

collect() {
  run_in "$CASE_ROOT" "$PYTHON" -I "$COLLECT" "$@"
}

# collect.py finds the main checkout from its own place, so report runs a copy inside a repo.
report() {
  run_in "$CASE_ROOT" "$PYTHON" -I "${COPY:-$REPO}/test/model-sweep/collect.py" report "$@"
}

new_case() {
  CASE="$1"
  CASE_FAILS=0
  CASE_ROOT="${RUNS}/${CASE}"
  REPO="${CASE_ROOT}/main checkout"
  TREES="${REPO}/.claude/worktrees"
  BASE=""
  FROM=""
  COPY=""
  mkdir -p "${CASE_ROOT}/bin" "${CASE_ROOT}/tmp" || die "cannot create ${CASE_ROOT}"
  cat >"${CASE_ROOT}/bin/gh" <<'EOF'
#!/bin/sh
# Stub: `gh pr list --head <branch> ...` prints the commits that gh-prs lists for the branch,
# one "<branch> <commit>" per line. It fails while gh-fails exists and runs gh-hook first.
echo "$*" >>"$GH_STUB/gh.log"
[ ! -x "$GH_STUB/gh-hook" ] || "$GH_STUB/gh-hook" "$4" || exit 3
[ ! -e "$GH_STUB/gh-fails" ] || exit 1
[ "$1 $2 $3" = "pr list --head" ] || exit 2
[ ! -e "$GH_STUB/gh-prs" ] || awk -v branch="$4" '$1 == branch { print $2 }' "$GH_STUB/gh-prs"
EOF
  chmod +x "${CASE_ROOT}/bin/gh" || die "cannot write the stub gh"
  export GH_STUB="$CASE_ROOT"
  export PATH="${CASE_ROOT}/bin:${BASE_PATH}"
  [ "$(command -v gh)" = "${CASE_ROOT}/bin/gh" ] || die "the stub gh is not first on PATH"
  echo "  ${CASE}"
}

set_kind() {
  KIND="$1"
  case "$KIND" in
    model)
      PREFIX="sweep-20260102-0304"
      RUN_LOGS="test/model-sweep/runs"
      OTHER_PREFIX="quality-sweep-20260102-0304"
      OTHER_RUN_LOGS="test/quality-sweep/runs"
      ;;
    quality)
      PREFIX="quality-sweep-20260102-0304"
      RUN_LOGS="test/quality-sweep/runs"
      OTHER_PREFIX="sweep-20260102-0304"
      OTHER_RUN_LOGS="test/model-sweep/runs"
      ;;
  esac
}

# A repo of its own at $1, on main, with nothing committed yet.
new_repo() {
  mkdir -p "$1" || die "cannot create $1"
  git -c init.defaultBranch=main init -q --template= "$1" \
    || die "git init failed in $1 (a sandbox that blocks .git folders under runs/ does this)"
  is_repo_root "$1" || die "$1 did not become a repo"
}

# The main checkout of a sweep: one commit, and the ignore lines of the toolkit's own repo.
sweep_repo() {
  new_repo "$REPO"
  printf '%s\n' '.claude/worktrees/**' 'test/**/runs/**' >"${REPO}/.gitignore"
  printf 'one\n' >"${REPO}/file.txt"
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm base
  BASE="$(git -C "$REPO" rev-parse HEAD)"
}

# $1 a worktree, $2 the line to add to its file.txt and commit
commit_in() {
  printf '%s\n' "$2" >>"$1/file.txt" || die "cannot write in $1"
  tgit "$1" commit -qam "$2"
}

# $1 the name of one of the sweep's worktrees
head_of() {
  git -C "${TREES}/${PREFIX}-$1" rev-parse HEAD
}

gh_calls() {
  cat "${CASE_ROOT}/gh.log" 2>/dev/null
}

gh_call() {
  echo "pr list --head $1 --state all --json headRefOid --jq .[].headRefOid"
}

# From now on the stub gh moves branch $1 one commit further each time it is asked about it,
# the way a commit lands while worktrees.sh waits for gh.
moves_while_asked() {
  local next
  next="$(tgit "$REPO" commit-tree "$1^{tree}" -p "$1" -m late)" || die "cannot prepare a commit"
  export RACY_REPO="$REPO" RACY_BRANCH="$1" RACY_NEXT="$next"
  cat >"${CASE_ROOT}/gh-hook" <<'EOF'
#!/bin/sh
[ "$1" = "$RACY_BRANCH" ] || exit 0
[ "$(git -C "$RACY_REPO" rev-parse --show-toplevel)" = "$RACY_REPO" ] || exit 1
git -C "$RACY_REPO" update-ref "refs/heads/$RACY_BRANCH" "$RACY_NEXT"
EOF
  chmod +x "${CASE_ROOT}/gh-hook" || die "cannot write the gh hook"
}

# Names and checksums of every file under the given folders, .git included.
snapshot() {
  local dir
  for dir in "$@"; do
    (cd "$dir" && find . -type f -print0 | sort -z | xargs -0 cksum)
  done
}

# The main checkout for merge-order.sh: file.txt holds a version line and the lines 2 to 31.
merge_repo() {
  local n=2
  new_repo "$REPO"
  {
    echo 'version: "1.0"'
    while [ "$n" -le 31 ]; do
      echo "line $n"
      n=$((n + 1))
    done
  } >"${REPO}/file.txt"
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm base
  BASE="$(git -C "$REPO" rev-parse HEAD)"
}

# Gives line $1 of file.txt in the main checkout the text $2.
set_line() {
  awk -v n="$1" -v text="$2" 'NR == n { print text; next } { print }' "${REPO}/file.txt" \
    >"${REPO}/file.tmp" && mv "${REPO}/file.tmp" "${REPO}/file.txt" || die "cannot edit file.txt"
}

# Commits what changed in the main checkout on the branch $1, which starts at main unless it
# exists, and leaves the main checkout on main.
commit_on() {
  if git -C "$REPO" show-ref --verify --quiet "refs/heads/$1"; then
    tgit "$REPO" checkout -q "$1"
  else
    tgit "$REPO" checkout -q -b "$1" main
  fi
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm "$1"
  tgit "$REPO" checkout -q main
}

# A commit on the branch $1 with new texts for lines of file.txt: the rest are pairs of a line
# number and its new text.
change_lines() {
  local branch="$1"
  shift
  while [ $# -ge 2 ]; do
    set_line "$1" "$2"
    shift 2
  done
  commit_on "$branch"
}

# Runs merge-order.sh on the three commits and checks exit code, output and that nothing in
# the repo changed. $1 the exit code, $2 the output, the rest the arguments.
assert_merge_order() {
  local want_exit="$1" want_out="$2" before
  shift 2
  before="$(snapshot "$REPO")"
  merge_order "$@"
  assert_exit "$want_exit"
  assert_out "$want_out"
  assert_eq "the repo after merge-order.sh" "$before" "$(snapshot "$REPO")"
}

# The main checkout for collect.py report: a copy of the script, and the fixture run logs of
# the cheap-model test with the log of a killed test beside them.
report_repo() {
  new_repo "$REPO"
  mkdir -p "${REPO}/test/model-sweep" "${REPO}/test/cheap-model-test/runs" || die "cannot build ${REPO}"
  cp "$COLLECT" "${REPO}/test/model-sweep/collect.py" || die "cannot copy collect.py"
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm base
  cp -R "${FIXTURES}/cheap-model-test-runs/." "${REPO}/test/cheap-model-test/runs/" \
    || die "cannot copy the fixture run logs"
  mkdir "${REPO}/test/cheap-model-test/runs/2026-01-02-0340-beta" || die "cannot build ${REPO}"
}

# Writes $2 as the only item file of the sweep $1 and expects report to refuse it with $3.
refused_item() {
  local file
  file="${REPO}/$(sweep_logs "$1")/$1/items/one.json"
  mkdir -p "$(dirname "$file")" || die "cannot create the items folder"
  printf '%s\n' "$2" >"$file"
  report "$1"
  assert_exit 2
  assert_out ""
  assert_err "collect.py: cannot use ${file}: $3"
}

# Writes $1 as the results.json of a run log that the only item file of a model sweep names,
# and expects report to refuse it with $2.
refused_results() {
  local sweep="sweep-20260102-0304" run="${REPO}/test/cheap-model-test/runs/odd"
  mkdir -p "$run" "${REPO}/test/model-sweep/runs/${sweep}/items" || die "cannot create a run log"
  printf '%s\n' "$1" >"${run}/results.json"
  printf '%s\n' '{"name": "one", "type": "docs", "test_runs": {"before": "test/cheap-model-test/runs/odd"}}' \
    >"${REPO}/test/model-sweep/runs/${sweep}/items/one.json"
  report "$sweep"
  assert_exit 2
  assert_out ""
  assert_err "collect.py: cannot use ${run}/results.json: $2"
}

sweep_logs() {
  case "$1" in
    quality-*) echo "test/quality-sweep/runs" ;;
    *) echo "test/model-sweep/runs" ;;
  esac
}

# The main checkout for records.py, which finds it from its own place as collect.py does.
records_repo() {
  new_repo "$REPO"
  mkdir -p "${REPO}/test/quality-sweep" || die "cannot build ${REPO}"
  cp "$RECORDS" "${REPO}/test/quality-sweep/records.py" || die "cannot copy records.py"
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm base
  LISTS="${REPO}/test/quality-sweep/runs"
}

records() {
  run_in "$CASE_ROOT" "$PYTHON" -I "${COPY:-$REPO}/test/quality-sweep/records.py" "$@"
}

# Writes $2 as the item file of item $1.
item_file() {
  local dir="${LISTS}/${RECORDS_SWEEP}/items"
  mkdir -p "$dir" || die "cannot create $dir"
  printf '%s\n' "$2" >"${dir}/$1.json"
}

# ideas.md or waiting.md from its first section on, without the title above it.
sections_of() {
  sed -n '/^## /,$p' "${LISTS}/$1"
}

# Both lists as they are now, to show later that a refused call changed neither.
lists_now() {
  cat "${LISTS}/ideas.md" "${LISTS}/waiting.md" 2>&1
}

# An idea as an item file holds it. $1 its id, $2 its value, $3 what it is.
idea_json() {
  printf '{"id": "%s", "value": "%s", "what": "%s", "where": "the place", "why": "the reason", "from": "the source"}' \
    "$1" "$2" "$3"
}

# The four lines of that idea in ideas.md. $1 its key, $2 what it is.
idea_lines() {
  printf -- '- **%s**: %s\n  - Where: the place\n  - Why: the reason\n  - From: the source\n' "$1" "$2"
}

# Expects records.py to refuse the arguments after $1 with the line $1 on stderr.
refused() {
  local line="$1"
  shift
  records "$@"
  assert_exit 2
  assert_out ""
  assert_err "$line"
}

# Expects a fold of alpha to refuse the item file text $1 for the reason $2, and to leave
# both lists as $3 holds them.
refused_fold() {
  local file="${LISTS}/${RECORDS_SWEEP}/items/alpha.json"
  item_file alpha "$1"
  records fold "$RECORDS_SWEEP" alpha
  assert_exit 2
  assert_out ""
  assert_err "records.py: cannot use ${file}: $2"
  assert_eq "the lists after a refused fold" "$3" "$(lists_now)"
}

# --- worktrees.sh ----------------------------------------------------------

case_worktrees_usage() {
  local good="sweep-20260102-0304" bad
  sweep_repo

  worktrees
  assert_exit 2
  assert_err "usage: worktrees.sh add-base <prefix> <base-sha>"
  worktrees add-base
  assert_exit 2
  worktrees frobnicate "$good"
  assert_exit 2
  assert_err "usage: worktrees.sh add-base <prefix> <base-sha>"
  worktrees add-base "$good"
  assert_exit 2
  worktrees add-base "$good" "$BASE" extra
  assert_exit 2
  worktrees add "$good" "$BASE"
  assert_exit 2
  worktrees remove "$good" extra
  assert_exit 2

  for bad in sweep-2026 sweep-20260102-0304x xsweep-20260102-0304 quality-20260102-0304 \
    quality-sweep-20260102 sweep-20260102-0304/x; do
    worktrees add-base "$bad" "$BASE"
    assert_exit 2
    assert_out ""
    assert_err "worktrees.sh: the prefix must look like sweep-YYYYMMDD-HHmm or quality-sweep-YYYYMMDD-HHmm: $bad"
  done

  for bad in Upper under_score -dash trailing- double--dash "two words" base; do
    worktrees add "$good" "$BASE" fine "$bad"
    assert_exit 2
    assert_out ""
    assert_err "worktrees.sh: not a usable name: $bad"
  done
  worktrees add "$good" "$BASE" twice other twice
  assert_exit 2
  assert_err "worktrees.sh: named twice: twice"

  assert_eq "worktrees after usage errors" "1" "$(git -C "$REPO" worktree list | wc -l | tr -d ' ')"
  assert_eq "branches after usage errors" "main" \
    "$(git -C "$REPO" for-each-ref --format='%(refname:short)' refs/heads)"
  [ ! -e "${REPO}/test" ] || fail "a usage error wrote a run log"

  mkdir "${CASE_ROOT}/no-repo" || die "cannot create a folder"
  FROM="${CASE_ROOT}/no-repo"
  worktrees add-base "$good" "$BASE"
  assert_exit 1
}

case_add_base() {
  local path
  sweep_repo
  path="${TREES}/${PREFIX}-base"

  worktrees add-base "$PREFIX" "$BASE"
  assert_exit 0
  assert_line "CREATED $path"
  assert_worktree "$path"
  assert_eq "head of the base worktree" "$BASE" "$(git -C "$path" rev-parse HEAD 2>/dev/null)"
  if git -C "$path" symbolic-ref -q HEAD >/dev/null; then fail "the base worktree is on a branch"; fi
  assert_eq "base-sha" "$BASE" "$(cat "${REPO}/${RUN_LOGS}/${PREFIX}/base-sha" 2>/dev/null)"
  [ ! -e "${REPO}/${OTHER_RUN_LOGS}" ] || fail "wrote a run log of the other kind of sweep"
  assert_eq "branches" "main" "$(git -C "$REPO" for-each-ref --format='%(refname:short)' refs/heads)"

  worktrees add-base "$PREFIX" "$BASE"
  assert_exit 1
  assert_err "worktrees.sh: already exists: $path"

  commit_in "$REPO" two
  worktrees add-base "$PREFIX" "$(git -C "$REPO" rev-parse HEAD)"
  assert_exit 1
  assert_err "worktrees.sh: this sweep started at $BASE, not at $(git -C "$REPO" rev-parse HEAD)"
  worktrees add-base "$PREFIX" no-such-commit
  assert_exit 1
  assert_err "worktrees.sh: not a commit: no-such-commit"
}

case_add() {
  local name
  sweep_repo

  worktrees add "$PREFIX" "$BASE" one two-words
  assert_exit 0
  for name in one two-words; do
    assert_line "CREATED ${TREES}/${PREFIX}-${name} ${PREFIX}/${name}"
    assert_worktree "${TREES}/${PREFIX}-${name}"
    assert_eq "branch of the worktree $name" "${PREFIX}/${name}" \
      "$(git -C "${TREES}/${PREFIX}-${name}" symbolic-ref --short HEAD 2>/dev/null)"
    assert_eq "head of the worktree $name" "$BASE" "$(head_of "$name" 2>/dev/null)"
  done
  assert_eq "base-sha" "$BASE" "$(cat "${REPO}/${RUN_LOGS}/${PREFIX}/base-sha" 2>/dev/null)"
  assert_eq "upstream of the new branches" "" "$(git -C "$REPO" config --get-regexp '^branch\.')"

  worktrees add "$PREFIX" "$BASE" three one
  assert_exit 1
  assert_err "worktrees.sh: already exists: ${TREES}/${PREFIX}-one"
  assert_no_branch "${PREFIX}/three"
  assert_no_worktree "${TREES}/${PREFIX}-three"

  tgit "$REPO" branch "${PREFIX}/four" "$BASE"
  worktrees add "$PREFIX" "$BASE" five four
  assert_exit 1
  assert_err "worktrees.sh: the branch already exists: ${PREFIX}/four"
  assert_no_branch "${PREFIX}/five"

  worktrees add "$OTHER_PREFIX" "$BASE" one
  assert_exit 0
  assert_line "CREATED ${TREES}/${OTHER_PREFIX}-one ${OTHER_PREFIX}/one"
  assert_eq "base-sha of the other kind of sweep" "$BASE" \
    "$(cat "${REPO}/${OTHER_RUN_LOGS}/${OTHER_PREFIX}/base-sha" 2>/dev/null)"

  commit_in "$REPO" two
  worktrees add "$PREFIX" HEAD six
  assert_exit 1
  assert_err_contains "worktrees.sh: this sweep started at $BASE, not at "
  assert_no_branch "${PREFIX}/six"
}

case_add_fails_halfway() {
  local prefix="sweep-20260102-0304" admin
  sweep_repo
  admin="${REPO}/.git/worktrees"
  mkdir -p "$admin" && chmod a-w "$admin" || die "cannot lock $admin"
  if [ -w "$admin" ]; then
    chmod u+w "$admin"
    echo "    (this user can write a read-only folder, skipping)"
    return 0
  fi

  worktrees add "$prefix" "$BASE" one two
  chmod u+w "$admin" || die "cannot unlock $admin"
  assert_exit 1
  assert_no_branch "${prefix}/one"
  assert_no_branch "${prefix}/two"

  worktrees add "$prefix" "$BASE" one two
  assert_exit 0
  assert_line "CREATED ${TREES}/${prefix}-one ${prefix}/one"
  assert_line "CREATED ${TREES}/${prefix}-two ${prefix}/two"
}

# Somebody else creates the branch after add has checked that there is none.
case_add_branch_created_meanwhile() {
  local prefix="sweep-20260102-0304" real
  sweep_repo
  real="$(command -v git)" || die "no git found"
  export REAL_GIT="$real" RACY_REPO="$REPO" RACY_BRANCH="${prefix}/one" RACY_BASE="$BASE"
  cat >"${CASE_ROOT}/bin/git" <<'EOF'
#!/bin/sh
# Stub: creates the branch $RACY_BRANCH right before the first git command that has it as an
# argument, then runs that command.
case " $* " in
  *" $RACY_BRANCH "*)
    if [ ! -e "$GH_STUB/raced" ]; then
      : >"$GH_STUB/raced"
      [ "$("$REAL_GIT" -C "$RACY_REPO" rev-parse --show-toplevel)" = "$RACY_REPO" ] || exit 1
      "$REAL_GIT" -C "$RACY_REPO" branch "$RACY_BRANCH" "$RACY_BASE" || exit 1
    fi
    ;;
esac
exec "$REAL_GIT" "$@"
EOF
  chmod +x "${CASE_ROOT}/bin/git" || die "cannot write the stub git"

  worktrees add "$prefix" "$BASE" one two
  rm "${CASE_ROOT}/bin/git" || die "cannot remove the stub git"
  assert_exit 1
  [ -e "${CASE_ROOT}/raced" ] || fail "the stub git never created the branch"
  # the branch is not the one of this call, so add must leave it
  assert_branch "${prefix}/one"
  assert_no_worktree "${TREES}/${prefix}-one"
  assert_no_branch "${prefix}/two"
  assert_no_worktree "${TREES}/${prefix}-two"
}

# The scripts take the folder above the git directory for the main checkout. Where the git
# directory is not the .git of a checkout, that folder is something else.
case_no_main_checkout() {
  local prefix="sweep-20260102-0304" elsewhere="${CASE_ROOT}/elsewhere.git"
  local bare="${CASE_ROOT}/bare" why="is not the .git folder of a main checkout: a sweep cannot run in a submodule or with the git directory elsewhere"
  mkdir -p "${REPO}/test/model-sweep" "${REPO}/test/quality-sweep" || die "cannot build ${REPO}"
  git -c init.defaultBranch=main init -q --template= --separate-git-dir "$elsewhere" "$REPO" \
    || die "git init failed in ${REPO}"
  is_repo_root "$REPO" || die "${REPO} did not become a repo"
  cp "$COLLECT" "${REPO}/test/model-sweep/" && cp "$RECORDS" "$ARTICLES" "${REPO}/test/quality-sweep/" \
    || die "cannot copy the scripts"
  # a feed that no sync can reach, should articles.py get that far
  printf '{"articles_feed": "http://127.0.0.1:9/feed"}\n' >"${REPO}/test/quality-sweep/config.json"
  tgit "$REPO" add -A
  tgit "$REPO" commit -qm base
  BASE="$(git -C "$REPO" rev-parse HEAD)"

  worktrees add-base "$prefix" "$BASE"
  assert_exit 1
  assert_out ""
  assert_err "worktrees.sh: ${elsewhere} ${why}"
  report "$prefix"
  assert_exit 2
  assert_err "collect.py: ${elsewhere} ${why}"
  records wait alpha "a line"
  assert_exit 2
  assert_err "records.py: ${elsewhere} ${why}"
  run_in "$CASE_ROOT" "$PYTHON" -I "${REPO}/test/quality-sweep/articles.py" sync
  assert_exit 2
  assert_err "articles.py: ${elsewhere} ${why}"
  [ ! -e "${CASE_ROOT}/test" ] && [ ! -e "${CASE_ROOT}/.claude" ] \
    || fail "a script wrote beside the git directory"

  # a bare repository named .git has no checkout around it either. Both commands name their
  # repository, so neither can reach another one
  git clone -q --bare --template= "$REPO" "${bare}/.git" || die "cannot clone ${REPO}"
  git --git-dir="${bare}/.git" worktree add -q "${bare}/tree" main || die "cannot add a worktree"
  is_repo_root "${bare}/tree" || die "${bare}/tree did not become a worktree"
  FROM="${bare}/tree"
  COPY="${bare}/tree"
  worktrees add-base "$prefix" "$BASE"
  assert_exit 1
  assert_err "worktrees.sh: ${bare}/.git ${why}"
  records wait alpha "a line"
  assert_exit 2
  assert_err "records.py: ${bare}/.git ${why}"
  [ ! -e "${bare}/test" ] && [ ! -e "${bare}/.claude" ] || fail "a script wrote beside the bare repository"
}

case_remove() {
  local name p
  sweep_repo
  p="${TREES}/${PREFIX}"

  worktrees add-base "$PREFIX" "$BASE"
  assert_exit 0
  worktrees add "$PREFIX" "$BASE" unchanged published unpublished moved-on racy dirty untracked \
    ignored-only locked gone detached switched
  assert_exit 0
  worktrees add "$OTHER_PREFIX" "$BASE" unchanged
  assert_exit 0
  tgit "$REPO" worktree add -q -b feature "${TREES}/feature" "$BASE"

  for name in published unpublished moved-on racy dirty; do
    commit_in "${p}-${name}" change
  done
  printf 'more\n' >>"${p}-dirty/file.txt"
  printf 'new\n' >"${p}-untracked/new.txt"
  mkdir -p "${p}-ignored-only/test/x/runs" && printf 'log\n' >"${p}-ignored-only/test/x/runs/log" \
    || die "cannot write an ignored file"
  tgit "$REPO" worktree lock "${p}-locked"
  rm -rf "${p:?}-gone"
  tgit "${p}-detached" checkout -q --detach
  tgit "${p}-switched" checkout -q -b elsewhere
  {
    echo "${PREFIX}/published $(head_of published)"
    echo "${PREFIX}/moved-on $BASE"
    echo "${PREFIX}/racy $(head_of racy)"
    echo "${PREFIX}/dirty $(head_of dirty)"
  } >"${CASE_ROOT}/gh-prs"
  moves_while_asked "${PREFIX}/racy"

  worktrees remove "$PREFIX"
  assert_exit 0
  assert_same_lines "what remove says" "REMOVED ${p}-base
REMOVED ${p}-unchanged
REMOVED ${p}-published
LEFT ${p}-unpublished: no pull request of ${PREFIX}/unpublished ends at this commit
LEFT ${p}-moved-on: no pull request of ${PREFIX}/moved-on ends at this commit
REMOVED ${p}-racy
LEFT branch ${PREFIX}/racy: it got a commit after the check
LEFT ${p}-dirty: uncommitted or untracked changes
LEFT ${p}-untracked: uncommitted or untracked changes
REMOVED ${p}-ignored-only
LEFT ${p}-locked: git worktree remove refused it
REMOVED ${p}-gone
REMOVED ${p}-detached
LEFT ${p}-switched: its branch elsewhere is not one of this sweep
REMOVED branch ${PREFIX}/detached
REMOVED branch ${PREFIX}/switched" "$OUT"

  for name in base unchanged published racy ignored-only gone detached; do
    assert_no_worktree "${p}-${name}"
  done
  for name in unpublished moved-on dirty untracked locked switched; do
    assert_worktree "${p}-${name}"
  done
  for name in unchanged published ignored-only gone detached switched; do
    assert_no_branch "${PREFIX}/${name}"
  done
  for name in unpublished moved-on racy dirty untracked locked; do
    assert_branch "${PREFIX}/${name}"
  done
  assert_eq "the commit that landed on racy" "$RACY_NEXT" \
    "$(git -C "$REPO" rev-parse "refs/heads/${PREFIX}/racy")"
  assert_worktree "${TREES}/${OTHER_PREFIX}-unchanged"
  assert_branch "${OTHER_PREFIX}/unchanged"
  assert_worktree "${TREES}/feature"
  assert_branch feature
  assert_branch elsewhere
  assert_same_lines "what gh was asked" "$(gh_call "${PREFIX}/published")
$(gh_call "${PREFIX}/unpublished")
$(gh_call "${PREFIX}/moved-on")
$(gh_call "${PREFIX}/racy")" "$(gh_calls)"

  : >"${CASE_ROOT}/gh-fails"
  worktrees remove "$PREFIX"
  assert_exit 0
  assert_line "LEFT ${p}-unpublished: could not ask for the pull request of ${PREFIX}/unpublished"
  assert_line "LEFT branch ${PREFIX}/racy: could not ask for the pull request of ${PREFIX}/racy"
  assert_not_contains "REMOVED"

  rm -f "${CASE_ROOT}/gh-fails" "${CASE_ROOT}/gh-hook"
  worktrees remove "$PREFIX"
  assert_exit 0
  assert_same_lines "what a later remove says" "LEFT ${p}-unpublished: no pull request of ${PREFIX}/unpublished ends at this commit
LEFT ${p}-moved-on: no pull request of ${PREFIX}/moved-on ends at this commit
LEFT branch ${PREFIX}/racy: no pull request of ${PREFIX}/racy ends at this commit
LEFT ${p}-dirty: uncommitted or untracked changes
LEFT ${p}-untracked: uncommitted or untracked changes
LEFT ${p}-locked: git worktree remove refused it
LEFT ${p}-switched: its branch elsewhere is not one of this sweep" "$OUT"
}

case_remove_branches() {
  local name
  sweep_repo

  worktrees add "$PREFIX" "$BASE" at-base published unpublished racy
  assert_exit 0
  worktrees add "$OTHER_PREFIX" "$BASE" published
  assert_exit 0
  for name in published unpublished racy; do
    commit_in "${TREES}/${PREFIX}-${name}" change
  done
  commit_in "${TREES}/${OTHER_PREFIX}-published" change
  {
    echo "${PREFIX}/published $(head_of published)"
    echo "${PREFIX}/racy $(head_of racy)"
  } >"${CASE_ROOT}/gh-prs"
  for name in at-base published unpublished racy; do
    tgit "$REPO" worktree remove "${TREES}/${PREFIX}-${name}"
  done
  tgit "$REPO" worktree remove "${TREES}/${OTHER_PREFIX}-published"
  moves_while_asked "${PREFIX}/racy"

  worktrees remove "$PREFIX"
  assert_exit 0
  assert_same_lines "what remove says" "REMOVED branch ${PREFIX}/at-base
REMOVED branch ${PREFIX}/published
LEFT branch ${PREFIX}/unpublished: no pull request of ${PREFIX}/unpublished ends at this commit
LEFT branch ${PREFIX}/racy: it got a commit after the check" "$OUT"
  assert_no_branch "${PREFIX}/at-base"
  assert_no_branch "${PREFIX}/published"
  assert_branch "${PREFIX}/unpublished"
  assert_eq "the commit that landed on racy" "$RACY_NEXT" \
    "$(git -C "$REPO" rev-parse "refs/heads/${PREFIX}/racy")"
  assert_branch "${OTHER_PREFIX}/published"
  assert_same_lines "what gh was asked" "$(gh_call "${PREFIX}/published")
$(gh_call "${PREFIX}/unpublished")
$(gh_call "${PREFIX}/racy")" "$(gh_calls)"

  # without base-sha no branch counts as unchanged
  rm -f "${REPO}/${RUN_LOGS}/${PREFIX}/base-sha" "${CASE_ROOT}/gh-hook"
  tgit "$REPO" branch "${PREFIX}/again" "$BASE"
  worktrees remove "$PREFIX"
  assert_exit 0
  assert_line "LEFT branch ${PREFIX}/again: no pull request of ${PREFIX}/again ends at this commit"
  assert_branch "${PREFIX}/again"
}

case_from_a_linked_worktree() {
  local prefix="quality-sweep-20260102-0304"
  sweep_repo
  tgit "$REPO" worktree add -q -b feature "${CASE_ROOT}/feature" "$BASE"
  FROM="${CASE_ROOT}/feature"

  worktrees add-base "$prefix" "$BASE"
  assert_exit 0
  assert_line "CREATED ${TREES}/${prefix}-base"
  worktrees add "$prefix" "$BASE" one
  assert_exit 0
  assert_line "CREATED ${TREES}/${prefix}-one ${prefix}/one"
  assert_eq "base-sha" "$BASE" "$(cat "${REPO}/test/quality-sweep/runs/${prefix}/base-sha" 2>/dev/null)"
  [ ! -e "${CASE_ROOT}/feature/test" ] || fail "the run log went into the linked worktree"
  [ ! -e "${CASE_ROOT}/feature/.claude" ] || fail "the worktrees went into the linked worktree"

  worktrees remove "$prefix"
  assert_exit 0
  assert_same_lines "what remove says" "REMOVED ${TREES}/${prefix}-base
REMOVED ${TREES}/${prefix}-one" "$OUT"
  assert_no_branch "${prefix}/one"
  assert_worktree "${CASE_ROOT}/feature"
}

case_backslash_in_path() {
  local prefix="sweep-20260102-0304"
  REPO="${CASE_ROOT}/back\\slash"
  TREES="${REPO}/.claude/worktrees"
  sweep_repo

  worktrees add-base "$prefix" "$BASE"
  assert_exit 0
  worktrees add "$prefix" "$BASE" one
  assert_exit 0
  worktrees remove "$prefix"
  assert_exit 0
  assert_same_lines "what remove says" "REMOVED ${TREES}/${prefix}-base
REMOVED ${TREES}/${prefix}-one" "$OUT"
}

# --- collect.py ------------------------------------------------------------

case_words() {
  local dir="${CASE_ROOT}/files"
  mkdir -p "${dir}/skill/references" || die "cannot create $dir"
  printf 'one two three' >"${dir}/skill/SKILL.md"
  printf 'four five\n' >"${dir}/skill/references/more.md"
  printf 'not counted\n' >"${dir}/skill/notes.txt"
  printf 'six seven eight nine\n' >"${dir}/rule.md"
  printf 'a\302\240b c d\n' >"${dir}/no-break-space.md"
  # the count must not come from the machine's `wc`: not every one counts the same
  printf '#!/bin/sh\necho 99\n' >"${CASE_ROOT}/bin/wc" && chmod +x "${CASE_ROOT}/bin/wc" \
    || die "cannot write the stub wc"

  collect words "${dir}/skill"
  assert_exit 0
  assert_out 5
  collect words "${dir}/rule.md"
  assert_exit 0
  assert_out 4
  # a UTF-8 locale would count the no-break space as a gap between two words
  run_in "$CASE_ROOT" env LC_ALL=en_US.UTF-8 "$PYTHON" -I "$COLLECT" words "${dir}/no-break-space.md"
  assert_exit 0
  assert_out 3

  collect words "${dir}/nowhere"
  assert_exit 2
  assert_err "collect.py: neither a skill directory nor a rule file: ${dir}/nowhere"
  collect
  assert_exit 2
  assert_err "collect.py: usage: collect.py words <skill-dir | rule-file> | report <prefix>"
  collect words
  assert_exit 2
  collect report
  assert_exit 2
  collect report sweep-20260102-0304 extra
  assert_exit 2
}

case_report() {
  local items want
  report_repo
  items="${REPO}/${RUN_LOGS}/${PREFIX}/items"
  mkdir -p "$items" "${REPO}/${OTHER_RUN_LOGS}/${OTHER_PREFIX}/items" || die "cannot create $items"
  cp "${FIXTURES}/items/"*.json "$items/" || die "cannot copy the item files"
  if [ "$KIND" = quality ]; then
    cp "${FIXTURES}/items-quality/"*.json "$items/" || die "cannot copy the item files"
  fi
  # the sweep of the other kind that started in the same minute is not this one's
  printf 'not json\n' >"${REPO}/${OTHER_RUN_LOGS}/${OTHER_PREFIX}/items/alpha.json"
  want="$(cat "${FIXTURES}/report-${KIND}.txt")" || die "no expected report"

  report "$PREFIX"
  assert_exit 0
  assert_out "$want"

  # a run log counts once, and a killed one is listed once, however an item spells its path
  ln -s "$REPO" "${CASE_ROOT}/link" || die "cannot create a symlink"
  "$PYTHON" -I - "$items" "$REPO" "${CASE_ROOT}/link" <<'EOF' || die "cannot rewrite the item files"
import json
import sys

items, main, link = sys.argv[1:]


def rewrite(name, change):
    path = items + "/" + name + ".json"
    with open(path) as f:
        item = json.load(f)
    change(item["test_runs"])
    with open(path, "w") as f:
        json.dump(item, f)


def alpha(runs):
    before = runs["before"]
    runs["other"] += [main + "/" + before + "/", "./" + before, link + "/" + before]
    runs["after"] = main + "/" + runs["after"]


def beta(runs):
    runs["other"].append("./" + runs["after"])


rewrite("alpha", alpha)
rewrite("beta", beta)
EOF
  report "$PREFIX"
  assert_exit 0
  assert_out "$want"

  # the report is UTF-8 also where Python would write ASCII
  run_in "$CASE_ROOT" env LC_ALL=C "$PYTHON" -I -X utf8=0 \
    "${REPO}/test/model-sweep/collect.py" report "$PREFIX"
  assert_exit 0
  assert_out "$want"

  tgit "$REPO" worktree add -q --detach "${CASE_ROOT}/linked" HEAD
  COPY="${CASE_ROOT}/linked"
  report "$PREFIX"
  assert_exit 0
  assert_out "$want"
}

case_report_errors() {
  local model="sweep-20260102-0304" quality="quality-sweep-20260102-0304" bad file
  report_repo

  report "$model"
  assert_exit 2
  assert_err "collect.py: no item file under test/model-sweep/runs/${model}/items/ in ${REPO}"
  report "$quality"
  assert_exit 2
  assert_err "collect.py: no item file under test/quality-sweep/runs/${quality}/items/ in ${REPO}"
  for bad in sweep-2026 quality-20260102-0304 "${model}/.." "${model}x"; do
    report "$bad"
    assert_exit 2
    assert_err "collect.py: the prefix must look like sweep-YYYYMMDD-HHmm or quality-sweep-YYYYMMDD-HHmm: $bad"
  done

  refused_item "$model" '[]' "it does not hold an object"
  refused_item "$model" '{"name": "one", "type": "workflow-band"}' \
    "it needs a name and a type among skill, rule, docs, defect-fix, install-scripts"
  refused_item "$quality" '{"name": "one", "type": "bogus"}' \
    "it needs a name and a type among skill, rule, docs, defect-fix, install-scripts, workflow-band"
  refused_item "$model" '{"name": "one", "type": "skill", "words_before": 1}' \
    "a skill needs the number words_after"
  refused_item "$model" '{"name": "one", "type": "docs", "test_runs": {"other": "x"}}' \
    "test_runs must be an object, and its field other a list"
  refused_item "$model" '{"name": "one", "type": "docs", "agent_usage": 5}' \
    "agent_usage must be an object or null"

  file="${REPO}/test/model-sweep/runs/${model}/items/one.json"
  printf 'not json\n' >"$file"
  report "$model"
  assert_exit 2
  assert_err_contains "collect.py: cannot read ${file}: "

  printf '%s\n' '{"name": "one", "type": "docs", "test_runs": {"before": "test/cheap-model-test/runs/nowhere"}}' >"$file"
  report "$model"
  assert_exit 2
  assert_err_contains "collect.py: cannot read ${REPO}/test/cheap-model-test/runs/nowhere/results.json: "

  refused_results '{"tasks": [{"id": "t"}], "task_set_size": 1, "cost": {"models": {}}, "counts": {}, "usage_window": {}, "started": "x"}' \
    "tasks must be a list, and each task an object with an id and a result"
  # what the report adds up or prints as a number
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {"m": {"inputTokens": "many"}}}, "counts": {}, "usage_window": {}, "started": "x"}' \
    "each figure of cost and counts that the report adds up must be a number"
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {}, "total_usd": "1.75"}, "counts": {}, "usage_window": {}, "started": "x"}' \
    "each figure of cost and counts that the report adds up must be a number"
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {}}, "counts": {"headless_calls": [12]}, "usage_window": {}, "started": "x"}' \
    "each figure of cost and counts that the report adds up must be a number"
  # two of these would add up to infinity
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {"m": {"costUSD": 1e308}}}, "counts": {}, "usage_window": {}, "started": "x"}' \
    "each figure of cost and counts that the report adds up must be a number"
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {}}, "counts": {}, "usage_window": {"last": {"five_hour": {"utilization": "half"}}}, "started": "x"}' \
    "in a reading of usage_window, at must be a time and utilization a number"
  refused_results '{"tasks": [], "task_set_size": 0, "cost": {"models": {}}, "counts": {}, "usage_window": {"first": {"five_hour": {"at": 5}}}, "started": "x"}' \
    "in a reading of usage_window, at must be a time and utilization a number"
}

# glob characters in the path of the main checkout, and a space at its end
case_report_brackets_in_path() {
  local prefix="sweep-20260102-0304" items
  REPO="${CASE_ROOT}/main [v2] "
  report_repo
  items="${REPO}/test/model-sweep/runs/${prefix}/items"
  mkdir -p "$items" && cp "${FIXTURES}/items/docs.json" "$items/" || die "cannot copy an item file"

  report "$prefix"
  assert_exit 0
  assert_line '- `docs`: https://example.invalid/pull/3'
}

# --- records.py and articles.py --------------------------------------------

case_records_fold() {
  records_repo
  item_file alpha "{\"name\": \"alpha\", \"type\": \"skill\",
    \"ideas\": [$(idea_json first high 'The first\n   idea'), $(idea_json second low 'The second idea')],
    \"ideas_settled\": [\"alpha/never-listed\"],
    \"waiting\": [\"a fix that pull request 9 blocks\", \"an   edit whose proof could not run\"]}"
  item_file beta "{\"name\": \"beta\", \"type\": \"rule\",
    \"ideas\": [$(idea_json third medium 'The third idea')], \"waiting\": [\"not reached\"]}"

  records fold "$RECORDS_SWEEP" alpha beta
  assert_exit 0
  assert_out "ADDED alpha/first
ADDED alpha/second
ADDED beta/third
WAITING alpha: a fix that pull request 9 blocks
WAITING alpha: an edit whose proof could not run
WAITING beta: not reached"
  assert_eq "the title of ideas.md" "# Ideas" "$(head -n 1 "${LISTS}/ideas.md")"
  assert_eq "the title of waiting.md" "# Waiting" "$(head -n 1 "${LISTS}/waiting.md")"
  assert_eq "ideas.md" "## High

$(idea_lines alpha/first 'The first idea')

## Medium

$(idea_lines beta/third 'The third idea')

## Low

$(idea_lines alpha/second 'The second idea')" "$(sections_of ideas.md)"
  assert_eq "waiting.md" "## alpha

- a fix that pull request 9 blocks
- an edit whose proof could not run

## beta

- not reached" "$(sections_of waiting.md)"

  # the idea already listed keeps its place and its words, the settled one goes, and the
  # waiting lines of alpha change while those of beta stay
  item_file alpha "{\"name\": \"alpha\", \"type\": \"skill\",
    \"ideas\": [$(idea_json first low 'Other words'), $(idea_json fourth high 'The fourth idea')],
    \"ideas_settled\": [\"beta/third\"],
    \"waiting\": [\"only this line now\"]}"
  records fold "$RECORDS_SWEEP" alpha
  assert_exit 0
  assert_out "SETTLED beta/third
LISTED alpha/first
ADDED alpha/fourth
WAITING alpha: only this line now"
  assert_eq "ideas.md after the second fold" "## High

$(idea_lines alpha/first 'The first idea')
$(idea_lines alpha/fourth 'The fourth idea')

## Medium

## Low

$(idea_lines alpha/second 'The second idea')" "$(sections_of ideas.md)"
  assert_eq "waiting.md after the second fold" "## alpha

- only this line now

## beta

- not reached" "$(sections_of waiting.md)"

  item_file alpha '{"name": "alpha", "type": "skill", "waiting": []}'
  records fold "$RECORDS_SWEEP" alpha
  assert_exit 0
  assert_out ""
  assert_eq "waiting.md without the lines of alpha" "## beta

- not reached" "$(sections_of waiting.md)"

  # an item file without `waiting` says nothing about the lines of its item
  item_file beta '{"name": "beta", "type": "rule"}'
  records fold "$RECORDS_SWEEP" beta
  assert_exit 0
  assert_out ""
  assert_eq "waiting.md after an item file without waiting" "## beta

- not reached" "$(sections_of waiting.md)"
}

case_records_wait() {
  local before
  records_repo

  records wait alpha "a   line  with spaces"
  assert_exit 0
  assert_out "WAITING alpha: a line with spaces"
  records wait alpha "a line with spaces"
  assert_exit 0
  assert_out "WAITING alpha: a line with spaces"
  records wait alpha "a second line"
  assert_exit 0
  records wait beta "not reached"
  assert_exit 0
  assert_out "WAITING beta: not reached"
  assert_eq "the title of waiting.md" "# Waiting" "$(head -n 1 "${LISTS}/waiting.md")"
  assert_eq "waiting.md" "## alpha

- a line with spaces
- a second line

## beta

- not reached" "$(sections_of waiting.md)"
  [ ! -e "${LISTS}/ideas.md" ] || fail "wait wrote ideas.md"

  # the copy in a linked worktree writes the list of the main checkout
  tgit "$REPO" worktree add -q --detach "${CASE_ROOT}/linked" HEAD
  COPY="${CASE_ROOT}/linked"
  records wait gamma "from a linked worktree"
  assert_exit 0
  assert_eq "waiting.md after a wait from a linked worktree" "## alpha

- a line with spaces
- a second line

## beta

- not reached

## gamma

- from a linked worktree" "$(sections_of waiting.md)"
  [ ! -e "${CASE_ROOT}/linked/test/quality-sweep/runs" ] || fail "the list went into the linked worktree"

  # a write puts a finished copy in the place of the list and never writes over the list, so
  # one that stops halfway leaves the list whole: the file under its second name stays as it was
  before="$(cat "${LISTS}/waiting.md")"
  ln "${LISTS}/waiting.md" "${CASE_ROOT}/waiting-before" || die "cannot link waiting.md"
  records wait delta "one more line"
  assert_exit 0
  assert_eq "the file that held the list before the write" "$before" "$(cat "${CASE_ROOT}/waiting-before")"
  case "$(ls "$LISTS")" in
    '' | waiting.md) ;;
    *) fail "a write left more than the list: $(ls "$LISTS")" ;;
  esac

  # a list that is a link stays one, and the file it points to gets the line
  mv "${LISTS}/waiting.md" "${CASE_ROOT}/elsewhere.md" \
    && ln -s "${CASE_ROOT}/elsewhere.md" "${LISTS}/waiting.md" || die "cannot link waiting.md"
  records wait delta "through the link"
  assert_exit 0
  [ -L "${LISTS}/waiting.md" ] || fail "the write put a file in the place of the link"
  grep -qxF -- "- through the link" "${CASE_ROOT}/elsewhere.md" \
    || fail "the line did not reach the file that the link points to"
}

case_records_idea() {
  records_repo

  records idea alpha/one high "What   it is" "the place" "the reason" "the source"
  assert_exit 0
  assert_out "ADDED alpha/one"
  records idea alpha/one low "Other words" "another place" "another reason" "another source"
  assert_exit 0
  assert_out "LISTED alpha/one"
  records idea beta/two low "The second" "the place" "the reason" "the source"
  assert_exit 0
  assert_out "ADDED beta/two"
  assert_eq "the title of ideas.md" "# Ideas" "$(head -n 1 "${LISTS}/ideas.md")"
  assert_eq "ideas.md" "## High

$(idea_lines alpha/one 'What it is')

## Medium

## Low

$(idea_lines beta/two 'The second')" "$(sections_of ideas.md)"
  [ ! -e "${LISTS}/waiting.md" ] || fail "idea wrote waiting.md"

  # what somebody wrote by hand stays: a line above the ideas of a section, another section
  awk '{ print } /^## High$/ { print ""; print "Read these first." }' "${LISTS}/ideas.md" \
    >"${CASE_ROOT}/ideas.md" && printf '\n## Notes\n\nA note.\n' >>"${CASE_ROOT}/ideas.md" \
    && mv "${CASE_ROOT}/ideas.md" "${LISTS}/ideas.md" || die "cannot edit ideas.md"
  records idea gamma/three high "The third" "the place" "the reason" "the source"
  assert_exit 0
  records idea gamma/four medium "The fourth" "the place" "the reason" "the source"
  assert_exit 0
  assert_eq "ideas.md with what was written by hand" "## High

Read these first.

$(idea_lines alpha/one 'What it is')
$(idea_lines gamma/three 'The third')

## Medium

$(idea_lines gamma/four 'The fourth')

## Low

$(idea_lines beta/two 'The second')

## Notes

A note." "$(sections_of ideas.md)"
}

case_records_usage() {
  local usage="records.py: usage: records.py fold <quality-sweep-YYYYMMDD-HHmm> <item>... | wait <item> <line> | idea <item>/<id> <value> <what> <where> <why> <from>"
  local idea="records.py: an idea needs <item>/<id> in kebab-case, a value among high, medium, low, and the texts what, where, why and from"
  records_repo

  refused "$usage"
  refused "$usage" bogus alpha line
  refused "$usage" fold
  refused "$usage" fold "$RECORDS_SWEEP"
  refused "$usage" fold sweep-20260102-0304 alpha
  refused "$usage" fold "${RECORDS_SWEEP}x" alpha
  refused "$usage" fold "$RECORDS_SWEEP" Alpha
  refused "$usage" fold "$RECORDS_SWEEP" alpha ../beta
  refused "$usage" wait
  refused "$usage" wait alpha
  refused "$usage" wait alpha "   "
  refused "$usage" wait Alpha "a line"
  refused "$usage" wait alpha "a line" "one more"
  refused "$usage" idea
  refused "$usage" idea alpha high what where why from
  refused "$usage" idea alpha/one/two high what where why from
  refused "$usage" idea alpha/one high what where why
  refused "$usage" idea alpha/one high what where why from more
  refused "$idea" idea Alpha/one high what where why from
  refused "$idea" idea alpha/One high what where why from
  refused "$idea" idea alpha/one urgent what where why from
  refused "$idea" idea alpha/one high "  " where why from
  refused "$idea" idea alpha/one high what where why ""

  [ ! -e "$LISTS" ] || fail "a usage error wrote a list"
}

case_records_refused_items() {
  local file before
  local idea="an idea needs a kebab-case id, a value among high, medium, low, and the texts what, where, why and from"
  records_repo
  file="${LISTS}/${RECORDS_SWEEP}/items/alpha.json"
  records wait beta "stays as it is"
  assert_exit 0
  records idea beta/kept high "Stays as it is" "the place" "the reason" "the source"
  assert_exit 0
  before="$(lists_now)"

  records fold "$RECORDS_SWEEP" alpha
  assert_exit 2
  assert_err_contains "records.py: cannot read ${file}: "
  item_file alpha 'not json'
  records fold "$RECORDS_SWEEP" alpha
  assert_exit 2
  assert_err_contains "records.py: cannot read ${file}: "

  refused_fold '[]' "its name must be alpha" "$before"
  refused_fold '{"type": "skill"}' "its name must be alpha" "$before"
  # under the name of another item the fold would replace the lines of that item
  refused_fold '{"name": "beta", "waiting": ["written by the file of alpha"]}' \
    "its name must be alpha" "$before"
  refused_fold '{"name": "alpha", "ideas": {"id": "one"}}' "ideas must be a list" "$before"
  refused_fold '{"name": "alpha", "waiting": "a line"}' "waiting must be a list" "$before"
  # an empty value has to be a list too: an empty text as `waiting` would remove the item's lines
  refused_fold '{"name": "alpha", "waiting": ""}' "waiting must be a list" "$before"
  refused_fold '{"name": "alpha", "waiting": 0}' "waiting must be a list" "$before"
  refused_fold '{"name": "alpha", "ideas_settled": {}}' "ideas_settled must be a list" "$before"
  refused_fold '{"name": "alpha", "waiting": ["a line", "  "]}' \
    "each entry of waiting must be a text" "$before"
  refused_fold '{"name": "alpha", "ideas_settled": [{"key": "beta/kept"}]}' \
    "each entry of ideas_settled must be a text" "$before"
  refused_fold "{\"name\": \"alpha\", \"ideas\": [$(idea_json one urgent 'An idea')]}" "$idea" "$before"
  refused_fold "{\"name\": \"alpha\", \"ideas\": [$(idea_json Not-Kebab high 'An idea')]}" "$idea" "$before"

  # a good item file beside one that is refused changes nothing either
  item_file alpha '{"name": "alpha", "waiting": ["a line"]}'
  item_file gamma '{"name": "gamma", "ideas": "none"}'
  records fold "$RECORDS_SWEEP" alpha gamma
  assert_exit 2
  assert_eq "the lists after a fold with one refused item" "$before" "$(lists_now)"

  chmod a-w "${LISTS}/waiting.md" || die "cannot lock waiting.md"
  if [ -w "${LISTS}/waiting.md" ]; then
    echo "    (this user can write a read-only file, skipping the write error)"
  else
    records wait alpha "cannot be written"
    assert_exit 2
    assert_err_contains "records.py: cannot write ${LISTS}/waiting.md: "
  fi
  chmod u+w "${LISTS}/waiting.md" || die "cannot unlock waiting.md"
  assert_eq "the lists after a failed write" "$before" "$(lists_now)"
}

case_articles_selfcheck() {
  run_in "$CASE_ROOT" env TMPDIR="${CASE_ROOT}/tmp" "$PYTHON" -I "$ARTICLES" selfcheck
  assert_exit 0
}

# --- merge-order.sh --------------------------------------------------------

case_merge_same_value() {
  merge_repo
  change_lines ours 1 'version: "1.1"' 11 "ours"
  change_lines theirs 1 'version: "1.1"' 26 "theirs"

  assert_merge_order 0 "CLEAN ours then theirs
CLEAN theirs then ours" main ours theirs
  assert_merge_order 0 "CLEAN ${BASE} then theirs
CLEAN theirs then ${BASE}" "$BASE" "$BASE" theirs
}

case_merge_different_values() {
  merge_repo
  change_lines ours 1 'version: "1.1"' 11 "ours"
  change_lines theirs 1 'version: "1.2"' 26 "theirs"

  assert_merge_order 1 "CONFLICT ours then theirs: theirs does not merge after ours
  file.txt
CONFLICT theirs then ours: ours does not merge after theirs
  file.txt" main ours theirs
}

# git merges two changes only when at least one line that neither side changed lies between
# them.
case_merge_neighbouring_lines() {
  merge_repo
  change_lines ours 11 "ours"
  change_lines next-line 12 "theirs"
  change_lines one-line-between 13 "theirs"

  assert_merge_order 1 "CONFLICT ours then next-line: next-line does not merge after ours
  file.txt
CONFLICT next-line then ours: ours does not merge after next-line
  file.txt" main ours next-line
  assert_merge_order 0 "CLEAN ours then one-line-between
CLEAN one-line-between then ours" main ours one-line-between
}

# The default branch already holds the value that their branch sets on line 11, and our
# branch changes that line again. Squashed first, their branch brings nothing new on that line.
# Merged second, it meets our value there.
case_merge_one_order_only() {
  merge_repo
  change_lines theirs 11 "new" 26 "theirs"
  change_lines main 11 "new"
  change_lines ours 11 "newer"

  assert_merge_order 1 "CONFLICT ours then theirs: theirs does not merge after ours
  file.txt
CLEAN theirs then ours" main ours theirs
}

# Their branch started before the default branch changed line 11 and a second file, and
# changes both too.
case_merge_stale_branch() {
  local second
  merge_repo
  second="${REPO}/a folder/naïve name.txt"
  mkdir "${REPO}/a folder" && printf 'base\n' >"$second" || die "cannot write $second"
  commit_on main
  printf 'theirs\n' >"$second"
  change_lines theirs 11 "theirs"
  printf 'main\n' >"$second"
  change_lines main 11 "main"
  change_lines ours 26 "ours"

  assert_merge_order 1 "CONFLICT ours then theirs: theirs does not merge after ours
  a folder/naïve name.txt
  file.txt
CONFLICT theirs then ours: theirs does not merge into main
  a folder/naïve name.txt
  file.txt" main ours theirs
}

case_merge_head_and_fetch_head() {
  local unit="${CASE_ROOT}/unit" before
  merge_repo
  change_lines ours 1 'version: "1.1"' 11 "ours"
  change_lines theirs 1 'version: "1.1"' 26 "theirs"
  tgit "$REPO" worktree add -q "$unit" ours
  tgit "$unit" fetch -q "$REPO" theirs
  FROM="$unit"

  before="$(snapshot "$REPO" "$unit")"
  merge_order "$BASE" HEAD FETCH_HEAD
  assert_exit 0
  assert_out "CLEAN HEAD then FETCH_HEAD
CLEAN FETCH_HEAD then HEAD"
  assert_eq "the repo after merge-order.sh" "$before" "$(snapshot "$REPO" "$unit")"
}

case_merge_usage() {
  local before
  merge_repo
  change_lines ours 11 "ours"
  tgit "$REPO" checkout -q --orphan lonely
  tgit "$REPO" commit -qm lonely
  tgit "$REPO" checkout -q main
  before="$(snapshot "$REPO")"

  merge_order main ours
  assert_exit 2
  assert_err "usage: merge-order.sh <default-branch-tip> <our-branch> <their-branch>"
  merge_order main ours ours extra
  assert_exit 2
  merge_order main ours no-such-branch
  assert_exit 2
  assert_out ""
  assert_err "merge-order.sh: not a commit: no-such-branch"
  merge_order main ours lonely
  assert_exit 2
  assert_out ""
  assert_err "merge-order.sh: git merge-tree could not merge lonely after ours"
  assert_eq "the repo after merge-order.sh" "$before" "$(snapshot "$REPO")"

  mkdir "${CASE_ROOT}/no-repo" || die "cannot create a folder"
  FROM="${CASE_ROOT}/no-repo"
  merge_order main ours ours
  assert_exit 2
}

# --- runner ----------------------------------------------------------------

CASES="
worktrees_usage
model_add_base
quality_add_base
model_add
quality_add
add_fails_halfway
add_branch_created_meanwhile
no_main_checkout
model_remove
quality_remove
model_remove_branches
quality_remove_branches
from_a_linked_worktree
backslash_in_path
words
model_report
quality_report
report_errors
report_brackets_in_path
records_fold
records_wait
records_idea
records_usage
records_refused_items
articles_selfcheck
merge_same_value
merge_different_values
merge_neighbouring_lines
merge_one_order_only
merge_stale_branch
merge_head_and_fetch_head
merge_usage
"

WANTED="$*"
KNOWN=" $(printf '%s' "$CASES" | tr '\n' ' ') "
for name in $WANTED; do
  case "$KNOWN" in
    *" ${name} "*) ;;
    *) die "unknown case: ${name}" ;;
  esac
done

[ -n "$PYTHON" ] || die "no python3 found; collect.py needs it"
mkdir -p "$RUNS" || die "cannot create ${RUNS}"

for name in $CASES; do
  if [ -n "$WANTED" ]; then
    case " $WANTED " in *" $name "*) ;; *) continue ;; esac
  fi
  new_case "$name"
  case "$name" in
    model_* | quality_*)
      set_kind "${name%%_*}"
      "case_${name#*_}"
      ;;
    *) "case_${name}" ;;
  esac
  RAN=$((RAN + 1))
  if [ "$CASE_FAILS" -gt 0 ]; then
    TOTAL_FAILS=$((TOTAL_FAILS + 1))
  fi
done

echo
if [ "$TOTAL_FAILS" -eq 0 ]; then
  echo "All ${RAN} cases passed. Output: ${RUNS}"
  exit 0
fi
echo "${TOTAL_FAILS} of ${RAN} cases failed. Output: ${RUNS}"
exit 1
