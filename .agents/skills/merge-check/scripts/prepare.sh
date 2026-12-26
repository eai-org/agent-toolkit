#!/usr/bin/env bash
#
# Puts a pull request of this repo into a new folder, ready to check and to review:
#   pr.json    title, body, author, state, draft, branches and head of the PR
#   checks/    the PR merged with the newest base branch, or its head when they conflict
#   review/    the head of the PR
#   commits    the commits below, one `name=value` per line
# Prints `commits`: base branch, base, head, merge_base, merged (empty on a conflict), conflict (files).
#
# Usage: prepare.sh <PR number> <new-folder> [<repo>]
#   With <repo>: the commit checked out there, not pushed yet, in place of the head of the PR.

set -euo pipefail
# a git hook, or an alias in a linked worktree, sets GIT_DIR, which wins over `git -C`
unset $(git rev-parse --local-env-vars)
unset CDPATH

[ $# -ge 2 ] || { echo "usage: prepare.sh <PR number> <new-folder> [<repo>]" >&2; exit 2; }
url=https://github.com/eai-org/agent-toolkit.git
mkdir -p "$2"
dir="$(cd "$2" && pwd -P)"

gh pr view "$1" --repo eai-org/agent-toolkit \
  --json number,title,body,url,author,state,isDraft,baseRefName,headRefName,headRefOid >"$dir/pr.json"
field() { python3 -Ic 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$dir/pr.json" "$1"; }
head="$(field headRefOid)"
base_name="$(field baseRefName)"

git clone -q "$url" "$dir/checks"
in_checks() { git -C "$dir/checks" "$@"; }
in_checks remote set-url --push origin no-push
# for the commits that reviewers make in copies of review/
for setting in core.hooksPath=/dev/null commit.gpgsign=false tag.gpgsign=false; do
  in_checks config "${setting%%=*}" "${setting#*=}"
done
in_checks fetch -q origin "+refs/pull/$1/head:refs/pr/head"
if [ $# -ge 3 ]; then
  head="$(git -C "$3" rev-parse HEAD)"
  in_checks fetch -q "$(cd "$3" && pwd -P)" HEAD
fi
base="$(in_checks rev-parse "origin/$base_name")"
merge_base="$(in_checks merge-base "$base" "$head")"

merged='' conflict='' status=0
tree="$(in_checks merge-tree --write-tree --name-only --no-messages "$base" "$head")" || status=$?
case "$status" in
  0) merged="$(in_checks -c user.name=t -c user.email=t@example.invalid \
       commit-tree "$tree" -p "$base" -p "$head" -m merged)" ;;
  1) conflict="$(printf '%s\n' "$tree" | tail -n +2 | tr '\n' ' ')" ;;
  *) exit "$status" ;;
esac
in_checks checkout -q --detach "$head"
cp -R "$dir/checks" "$dir/review"
[ -z "$merged" ] || in_checks checkout -q --detach "$merged"

printf '%s\n' "base_name=$base_name" "base=$base" "head=$head" "merge_base=$merge_base" \
  "merged=$merged" "conflict=$conflict" | tee "$dir/commits"
