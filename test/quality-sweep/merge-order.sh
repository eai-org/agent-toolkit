#!/usr/bin/env bash
# Says whether two branches merge into the default branch without conflict in either order, each
# as a squash merge: the first branch is squashed onto the tip of the default branch, then the
# second branch is merged into that result (QUALITY-SWEEP.md).
# Usage: merge-order.sh <default-branch-tip> <our-branch> <their-branch>
# Each argument is anything git reads as a commit: a branch, a SHA, HEAD, FETCH_HEAD. Works on the
# repository of the current directory and leaves it as it is: it writes no ref, changes no
# worktree and no index, and keeps the objects it creates in a temporary folder.
# Prints one line per order: `CLEAN <first> then <second>`, or `CONFLICT <first> then <second>:`
# with the merge that fails, followed by the paths in conflict, one per line, indented by two
# spaces.
# Exit codes: 0 both orders are clean, 1 at least one is not, 2 usage error, an argument that is
# no commit, or a git command failed. Needs git 2.38 or later.
set -u

usage() {
  echo "usage: merge-order.sh <default-branch-tip> <our-branch> <their-branch>" >&2
  exit 2
}

fail() {
  echo "merge-order.sh: $*" >&2
  exit 2
}

[ $# -eq 3 ] || usage
objects="$(git rev-parse --path-format=absolute --git-path objects)" || exit 2
for name in "$@"; do
  git rev-parse --verify --quiet "$name^{commit}" >/dev/null || fail "not a commit: $name"
done
tip="$(git rev-parse --verify "$1^{commit}")" || exit 2
ours="$(git rev-parse --verify "$2^{commit}")" || exit 2
theirs="$(git rev-parse --verify "$3^{commit}")" || exit 2

# plain `mktemp -d` on macOS takes no notice of TMPDIR
scratch="$(mktemp -d "${TMPDIR:-/tmp}/merge-order.XXXXXX")" || fail "cannot create a temporary folder"
trap 'rm -rf "$scratch"' EXIT
# new objects go to the temporary folder, the repository's own are only read
export GIT_OBJECT_DIRECTORY="$scratch"
export GIT_ALTERNATE_OBJECT_DIRECTORIES="$objects${GIT_ALTERNATE_OBJECT_DIRECTORIES:+:$GIT_ALTERNATE_OBJECT_DIRECTORIES}"
# commit-tree fails without an author, and a machine may have no git identity
export GIT_AUTHOR_NAME=merge-order GIT_AUTHOR_EMAIL=merge-order@example.invalid
export GIT_COMMITTER_NAME=merge-order GIT_COMMITTER_EMAIL=merge-order@example.invalid

# Merges commit $2 into commit $1; $3 names this merge in an error message. Sets `tree` to the
# result when the merge is clean. Else sets `paths` to the paths in conflict and returns 1.
merge() {
  local out status
  out="$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$1" "$2")"
  status=$?
  tree="${out%%$'\n'*}"
  # git also ends with 1 for a commit it cannot read, and then prints no tree
  if [ "$status" -gt 1 ] || ! [[ "$tree" =~ ^[0-9a-f]{40,64}$ ]]; then
    fail "git merge-tree could not merge $3"
  fi
  paths=""
  [ "$out" = "$tree" ] || paths="${out#*$'\n'}"
  return "$status"
}

# $1 says which order and which merge of it fails.
conflict() {
  echo "CONFLICT $1"
  [ -z "$paths" ] || printf '%s\n' "$paths" | sed 's/^/  /'
}

# $1 and $3 are the two branches as the caller named them, in the order they merge; $2 and $4
# are their commits.
order() {
  local first="$1" second="$3" squash
  if ! merge "$tip" "$2" "$first into $tip_name"; then
    conflict "$first then $second: $first does not merge into $tip_name"
    return 1
  fi
  squash="$(git commit-tree "$tree" -p "$tip" -m squash)" || fail "git commit-tree failed"
  if ! merge "$squash" "$4" "$second after $first"; then
    conflict "$first then $second: $second does not merge after $first"
    return 1
  fi
  echo "CLEAN $first then $second"
}

tip_name="$1"
result=0
order "$2" "$ours" "$3" "$theirs" || result=1
order "$3" "$theirs" "$2" "$ours" || result=1
exit "$result"
