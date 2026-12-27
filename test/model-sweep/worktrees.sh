#!/usr/bin/env bash
# Worktrees and branches of one sweep: creates them, and at the end removes the ones that hold
# nothing unpublished. The prefix says which sweep it is: sweep-<YYYYMMDD-HHmm> is a model sweep
# (MODEL-SWEEP.md), quality-sweep-<YYYYMMDD-HHmm> a quality sweep (QUALITY-SWEEP.md).
# Usage: worktrees.sh add-base <prefix> <base-sha>
#        worktrees.sh add <prefix> <base-sha> <name>...
#        worktrees.sh remove <prefix>
# Works on the repository of the current directory, <main> being its main checkout, and only
# where the git directory is <main>/.git: not in a submodule. Writes the worktrees
# <main>/.claude/worktrees/<prefix>-base and <prefix>-<name>, the branches <prefix>/<name>, and
# base-sha in the sweep's run log: <main>/test/model-sweep/runs/<prefix>/ or
# <main>/test/quality-sweep/runs/<prefix>/. add creates nothing when one of its names is taken.
# remove also takes the sweep's branches that have no worktree left. It deletes a branch with
# commits only when a pull request, open or not, ends at the same commit (gh), and never deletes
# a remote branch.
# Exit codes: 0 done (remove says per worktree and branch what it left), 1 a path or branch
# already exists or a git command failed, 2 usage error.
set -u

usage() {
  echo "usage: worktrees.sh add-base <prefix> <base-sha>" >&2
  echo "       worktrees.sh add <prefix> <base-sha> <name>..." >&2
  echo "       worktrees.sh remove <prefix>" >&2
  exit 2
}

[ $# -ge 2 ] || usage
cmd="$1"
prefix="$2"
shift 2
case "$cmd" in add-base | add | remove) ;; *) usage ;; esac
if [[ "$prefix" =~ ^sweep-[0-9]{8}-[0-9]{4}$ ]]; then
  runs=test/model-sweep/runs
elif [[ "$prefix" =~ ^quality-sweep-[0-9]{8}-[0-9]{4}$ ]]; then
  runs=test/quality-sweep/runs
else
  echo "worktrees.sh: the prefix must look like sweep-YYYYMMDD-HHmm or quality-sweep-YYYYMMDD-HHmm: $prefix" >&2
  exit 2
fi

common="$(git rev-parse --path-format=absolute --git-common-dir)" || exit 1
main="$(cd "$(dirname "$common")" && pwd -P)" || exit 1
# in a submodule, or with the git directory elsewhere, that folder is not the main checkout
top="$(git -C "$main" rev-parse --show-toplevel 2>/dev/null)"
[ "${common##*/}" = .git ] && [ -n "$top" ] && [ "$top" -ef "$main" ] || {
  echo "worktrees.sh: $common is not the .git folder of a main checkout: a sweep cannot run in a submodule or with the git directory elsewhere" >&2
  exit 1
}
trees="$main/.claude/worktrees"
base_file="$main/$runs/$prefix/base-sha"

# Prints path, head and branch (or -) of each of the sweep's worktrees, tab-separated.
sweep_worktrees() {
  # awk -v would read a backslash in the path as an escape
  git -C "$main" worktree list --porcelain | want="$trees/$prefix-" awk '
    function flush() {
      if (path != "" && index(path, ENVIRON["want"]) == 1) printf "%s\t%s\t%s\n", path, head, branch
    }
    /^worktree / { flush(); path = substr($0, 10); head = ""; branch = "-" }
    /^HEAD / { head = $2 }
    /^branch refs\/heads\// { branch = substr($2, 12) }
    END { flush() }
  '
}

# Sets `base` to the commit every branch of this sweep starts at, and fails when an earlier call
# of the same sweep gave another one.
pin_base() {
  base="$(git -C "$main" rev-parse --verify --quiet "$1^{commit}")" || {
    echo "worktrees.sh: not a commit: $1" >&2
    exit 1
  }
  if [ -f "$base_file" ]; then
    [ "$(cat "$base_file")" = "$base" ] || {
      echo "worktrees.sh: this sweep started at $(cat "$base_file"), not at $base" >&2
      exit 1
    }
  else
    mkdir -p "$(dirname "$base_file")" && printf '%s\n' "$base" > "$base_file" || exit 1
  fi
}

# Prints why the commits of branch $1, which ends at commit $2, must stay. Prints nothing when a
# pull request ends at that commit.
keep_reason() {
  local prs
  prs="$(cd "$main" && gh pr list --head "$1" --state all --json headRefOid \
    --jq '.[].headRefOid' 2>/dev/null)" || {
    echo "could not ask for the pull request of $1"
    return
  }
  grep -qxF -- "$2" <<<"$prs" || echo "no pull request of $1 ends at this commit"
}

# Deletes branch $1 when it still ends at commit $2. Says why when it stays.
delete_branch() {
  if [ "$(git -C "$main" rev-parse --verify --quiet "refs/heads/$1")" != "$2" ]; then
    echo "LEFT branch $1: it got a commit after the check"
    return 1
  fi
  # -d would refuse a branch whose upstream is gone or that was squashed on merge
  git -C "$main" branch -D "$1" >/dev/null 2>&1 || {
    echo "LEFT branch $1: git branch -D refused it"
    return 1
  }
}

case "$cmd" in
  add-base)
    [ $# -eq 1 ] || usage
    pin_base "$1"
    path="$trees/$prefix-base"
    [ ! -e "$path" ] || { echo "worktrees.sh: already exists: $path" >&2; exit 1; }
    git -C "$main" worktree add --detach "$path" "$base" >/dev/null || exit 1
    echo "CREATED $path"
    ;;

  add)
    [ $# -ge 2 ] || usage
    sha="$1"
    shift
    names=" "
    for name in "$@"; do
      # `base` is the path of the detached base worktree
      [[ "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [ "$name" != base ] || {
        echo "worktrees.sh: not a usable name: $name" >&2
        exit 2
      }
      case "$names" in *" $name "*)
        echo "worktrees.sh: named twice: $name" >&2
        exit 2
        ;;
      esac
      names="$names$name "
    done
    pin_base "$sha"
    for name in "$@"; do
      path="$trees/$prefix-$name"
      branch="$prefix/$name"
      [ ! -e "$path" ] || { echo "worktrees.sh: already exists: $path" >&2; exit 1; }
      ! git -C "$main" show-ref --verify --quiet "refs/heads/$branch" || {
        echo "worktrees.sh: the branch already exists: $branch" >&2
        exit 1
      }
    done
    for name in "$@"; do
      path="$trees/$prefix-$name"
      branch="$prefix/$name"
      # the branch in a call of its own: when `worktree add -b` fails, nothing says whether the
      # branch it leaves is ours or one that somebody created since the check above
      git -C "$main" branch "$branch" "$base" >/dev/null || exit 1
      git -C "$main" worktree add "$path" "$branch" >/dev/null || {
        # a branch left here stops the next try
        delete_branch "$branch" "$base" >/dev/null
        exit 1
      }
      echo "CREATED $path $branch"
    done
    ;;

  remove)
    [ $# -eq 0 ] || usage
    base=""
    [ ! -f "$base_file" ] || base="$(cat "$base_file")"
    met=""
    while IFS=$'\t' read -r path head branch <&3; do
      met="$met$branch"$'\n'
      # a folder that is gone holds no changes, and git still has to forget the worktree
      if [ -e "$path" ]; then
        status="$(git -C "$path" status --porcelain 2>&1)" || {
          echo "LEFT $path: git status could not run"
          continue
        }
        if [ -n "$status" ]; then
          echo "LEFT $path: uncommitted or untracked changes"
          continue
        fi
      fi
      if [ "$branch" = - ]; then
        if [ -z "$base" ] || [ "$head" != "$base" ]; then
          echo "LEFT $path: detached and not at the sweep's base commit"
          continue
        fi
      elif [ "${branch#"$prefix"/}" = "$branch" ]; then
        echo "LEFT $path: its branch $branch is not one of this sweep"
        continue
      elif [ "$head" != "$base" ]; then
        why="$(keep_reason "$branch" "$head")"
        if [ -n "$why" ]; then
          echo "LEFT $path: $why"
          continue
        fi
      fi
      if ! git -C "$main" worktree remove "$path" 2>/dev/null; then
        echo "LEFT $path: git worktree remove refused it"
        continue
      fi
      echo "REMOVED $path"
      [ "$branch" != - ] || continue
      delete_branch "$branch" "$head"
    done 3< <(sweep_worktrees)

    # the sweep's branches that had no worktree of the sweep when remove started
    while read -r ref head <&3; do
      branch="${ref#refs/heads/}"
      ! grep -qxF -- "$branch" <<<"$met" || continue
      if [ "$head" != "$base" ]; then
        why="$(keep_reason "$branch" "$head")"
        if [ -n "$why" ]; then
          echo "LEFT branch $branch: $why"
          continue
        fi
      fi
      ! delete_branch "$branch" "$head" || echo "REMOVED branch $branch"
    done 3< <(git -C "$main" for-each-ref --format='%(refname) %(objectname)' "refs/heads/$prefix/")
    ;;
esac
