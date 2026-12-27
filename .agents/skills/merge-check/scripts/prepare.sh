#!/usr/bin/env bash
#
# Puts a pull request or a branch of this repo into a new folder, ready to check and to review:
#   pr.json    title, body, author, state, draft, branches and head of the PR; for a branch without an
#              open PR `number` is null and `body` has the messages of its commits
#   checks/    the PR or branch merged with the newest base branch, or its head when they conflict
#   review/    the head of the PR or branch
#   commits    the values below, one `name=value` per line
# Prints `commits`: target (`#<number>`, or the branch when it has no open PR), base branch, base, head,
# merge_base, merged (empty on a conflict), conflict (files), unpushed (commits of the local branch that
# are not in its head on GitHub, its base or the default branch), uncommitted (the folder with
# uncommitted changes of a branch without a PR).
#
# Usage, in the user's repo: prepare.sh <PR number or branch> <new-folder> [<repo>]
#   With <repo>: the commit checked out there, not pushed yet, in place of the head.
# Exit 3 after `skip <branch>: <reason>`, for a branch that is not to be checked.

set -euo pipefail
# a git hook, or an alias in a linked worktree, sets GIT_DIR, which wins over `git -C`
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
unset CDPATH

[ $# -ge 2 ] || { echo "usage: prepare.sh <PR number or branch> <new-folder> [<repo>]" >&2; exit 2; }
url=https://github.com/eai-org/agent-toolkit.git
# has to fail outside a repo, or local commits would be missed silently
[ $# -ge 3 ] || user_repo="$(git rev-parse --path-format=absolute --git-common-dir)"
mkdir -p "$2"
dir="$(cd "$2" && pwd -P)"
skip() { echo "skip $name: $1${uncommitted:+; uncommitted changes in $uncommitted}"; exit 3; }

name="$1" number='' merged_prs=''
if [[ "$1" =~ ^#?([0-9]+)$ ]]; then
  number="${BASH_REMATCH[1]}"
else
  look_up() { gh pr list --repo eai-org/agent-toolkit --head "$1" --state all \
    --json number,state,isCrossRepository >"$dir/prs.json"; }
  # a fork can have a branch with the same name
  prs() { python3 -Ic 'import json, sys; print(*[pr["number"] for pr in json.load(open(sys.argv[1]))
    if pr["state"] == sys.argv[2] and not pr["isCrossRepository"]])' "$dir/prs.json" "$1"; }
  look_up "$name"
  number="$(prs OPEN)"
  number="${number%% *}"
  merged_prs="$(prs MERGED)"
  # a PR is found only by the name that its branch was pushed under
  other="$(git config "branch.$name.merge" || true)"
  other="${other#refs/heads/}"
  if [ -z "$number" ] && [ "${other:-$name}" != "$name" ]; then
    look_up "$other"
    open="$(prs OPEN)"
    open="${open%% *}"
    # git cannot tell a branch pushed under that name from one stacked on it
    [ -z "$open" ] ||
      skip "it tracks origin/$other, which has PR #$open. To check that PR, push there and run /merge-check $open. A follow-up of its own is checked after git branch --unset-upstream $name"
    merged_prs="${merged_prs:+$merged_prs }$(prs MERGED)"
  fi
fi
if [ -n "$number" ]; then
  gh pr view "$number" --repo eai-org/agent-toolkit \
    --json number,title,body,url,author,state,isDraft,baseRefName,headRefName,headRefOid >"$dir/pr.json"
  field() { python3 -Ic 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$dir/pr.json" "$1"; }
  head="$(field headRefOid)"
  base_name="$(field baseRefName)"
  name="$(field headRefName)"
fi

git clone -q "$url" "$dir/checks"
in_checks() { git -C "$dir/checks" "$@"; }
in_checks remote set-url --push origin no-push
# for the commits that reviewers make in copies of review/
for setting in core.hooksPath=/dev/null commit.gpgsign=false tag.gpgsign=false; do
  in_checks config "${setting%%=*}" "${setting#*=}"
done
if [ -n "$number" ]; then
  in_checks fetch -q origin "+refs/pull/$number/head:refs/pr/head"
else
  base_name="$(in_checks symbolic-ref --short refs/remotes/origin/HEAD)"
  base_name="${base_name#origin/}"
  on_github="$(in_checks rev-parse -q --verify "refs/remotes/origin/$name")" || on_github=''
  head="$on_github"
fi

unpushed='' uncommitted=''
if [ $# -ge 3 ]; then
  head="$(git -C "$3" rev-parse HEAD)"
  in_checks fetch -q "$(cd "$3" && pwd -P)" HEAD
elif git show-ref -q --verify "refs/heads/$name"; then
  in_checks fetch -q "$user_repo" "+refs/heads/$name:refs/local/head"
  # not --remotes, since a commit that another branch on GitHub has is still not in the head
  unpushed="$(in_checks rev-list refs/local/head --not ${head:+"$head"} "origin/$base_name" origin/HEAD | tr '\n' ' ')"
  if [ -z "$number" ]; then
    [ -n "$on_github" ] && [ -z "$unpushed" ] || head="$(in_checks rev-parse refs/local/head)"
    folder="$(git worktree list --porcelain | awk -v branch="branch refs/heads/$name" '
      sub(/^worktree /, "") { folder = $0 }
      $0 == branch { found = folder }
      END { print found }')"
    # git still lists a worktree whose folder was deleted by hand
    if [ -d "$folder" ]; then
      # without the variable `git status` can rewrite the index
      changes="$(GIT_OPTIONAL_LOCKS=0 git -C "$folder" status --porcelain -unormal)"
      [ -z "$changes" ] || uncommitted="$folder"
    fi
  fi
fi

if [ -z "$number" ]; then
  [ "$name" != "$base_name" ] || skip 'it is the default branch'
  [ -n "$head" ] || [ -z "$merged_prs" ] || skip "merged as PR #${merged_prs%% *}"
  [ -n "$head" ] || skip 'no such branch, neither local nor on GitHub'
fi
base="$(in_checks rev-parse "origin/$base_name")"
merge_base="$(in_checks merge-base "$base" "$head")"
if [ -z "$number" ]; then
  [ "$merge_base" != "$head" ] || skip "it has no commit that $base_name lacks"
  # PRs are squash-merged, so git alone cannot tell that a branch is merged
  for pr in $merged_prs; do
    in_checks fetch -q origin "refs/pull/$pr/head"
    ! in_checks merge-base --is-ancestor "$head" FETCH_HEAD || skip "merged as PR #$pr"
  done
  [ -z "$on_github" ] || in_checks merge-base --is-ancestor "$on_github" "$head" ||
    skip 'the local branch and the one on GitHub each have a commit that the other lacks'
  ! in_checks diff --quiet "$merge_base" "$head" || skip "it changes nothing that $base_name lacks"
  # a PR has an author, a branch only its commits. With <repo> the new commits are the run's own
  if [ $# -lt 3 ]; then
    me="$(git config user.email || true)"
    others="$(in_checks log --no-merges --format=%ae "$merge_base..$head" |
      { grep -vixF -- "${me:-none}" || true; } | sort -u | paste -sd ' ' -)"
    [ -z "$others" ] || skip "it has commits by others: $others. If they are yours, open a PR and check that"
  fi
  in_checks log --reverse --no-merges --format=%B "$merge_base..$head" | python3 -Ic 'import json, sys
json.dump({"number": None, "headRefName": sys.argv[1], "baseRefName": sys.argv[2], "headRefOid": sys.argv[3],
  "body": sys.stdin.buffer.read().decode(errors="replace")}, sys.stdout)' "$name" "$base_name" "$head" >"$dir/pr.json"
fi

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

printf '%s\n' "target=${number:+#}${number:-$name}" "base_name=$base_name" "base=$base" "head=$head" \
  "merge_base=$merge_base" "merged=$merged" "conflict=$conflict" "unpushed=$unpushed" \
  "uncommitted=$uncommitted" | tee "$dir/commits"
