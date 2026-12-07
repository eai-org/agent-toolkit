#!/usr/bin/env bash
# Worktrees and branches of one model sweep (MODEL-SWEEP.md): creates them, lists them, and at
# the end removes the ones that hold nothing unpublished.
# Usage: worktrees.sh add-base <prefix> <base-sha>
#        worktrees.sh add <prefix> <base-sha> <name>...
#        worktrees.sh list <prefix>
#        worktrees.sh remove <prefix>
# Works on the repository of the current directory, <main> being its main checkout. Writes the
# worktrees <main>/.claude/worktrees/<prefix>-base and <prefix>-<name>, the branches
# <prefix>/<name>, and <main>/test/model-sweep/runs/<prefix>/base-sha. remove reads origin
# (git ls-remote) and the open pull requests (gh), and never deletes a remote branch.
# Exit codes: 0 done (remove says per worktree what it left), 1 a path or branch already exists
# or a git command failed, 2 usage error.
set -u

usage() {
  echo "usage: worktrees.sh add-base <prefix> <base-sha>" >&2
  echo "       worktrees.sh add <prefix> <base-sha> <name>..." >&2
  echo "       worktrees.sh list <prefix>" >&2
  echo "       worktrees.sh remove <prefix>" >&2
  exit 2
}

[ $# -ge 2 ] || usage
cmd="$1"
prefix="$2"
shift 2
[[ "$prefix" =~ ^sweep-[0-9]{8}-[0-9]{4}$ ]] || {
  echo "worktrees.sh: the prefix must look like sweep-YYYYMMDD-HHmm: $prefix" >&2
  exit 2
}

common="$(git rev-parse --path-format=absolute --git-common-dir)" || exit 1
main="$(cd "$(dirname "$common")" && pwd -P)" || exit 1
trees="$main/.claude/worktrees"
base_file="$main/test/model-sweep/runs/$prefix/base-sha"

# Prints path, head and branch (or -) of each of the sweep's worktrees, tab-separated.
sweep_worktrees() {
  git -C "$main" worktree list --porcelain | awk -v want="$trees/$prefix-" '
    function flush() {
      if (path != "" && index(path, want) == 1) printf "%s\t%s\t%s\n", path, head, branch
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
    for name in "$@"; do
      # `base` is the path of the detached base worktree
      [[ "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [ "$name" != base ] || {
        echo "worktrees.sh: not a usable name: $name" >&2
        exit 2
      }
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
      git -C "$main" worktree add -b "$branch" "$path" "$base" >/dev/null || exit 1
      echo "CREATED $path $branch"
    done
    ;;

  list)
    [ $# -eq 0 ] || usage
    while IFS=$'\t' read -r path head branch <&3; do
      state=clean
      [ -z "$(git -C "$path" status --porcelain 2>/dev/null)" ] || state=changed
      printf '%s\t%s\t%s\t%s\n' "$path" "$branch" "$head" "$state"
    done 3< <(sweep_worktrees)
    ;;

  remove)
    [ $# -eq 0 ] || usage
    base=""
    [ ! -f "$base_file" ] || base="$(cat "$base_file")"
    while IFS=$'\t' read -r path head branch <&3; do
      status="$(git -C "$path" status --porcelain 2>&1)" || {
        echo "LEFT $path: git status could not run"
        continue
      }
      if [ -n "$status" ]; then
        echo "LEFT $path: uncommitted or untracked changes"
        continue
      fi
      flag=""
      if [ "$branch" = - ]; then
        if [ -z "$base" ] || [ "$head" != "$base" ]; then
          echo "LEFT $path: detached and not at the sweep's base commit"
          continue
        fi
      elif [ "${branch#"$prefix"/}" = "$branch" ]; then
        echo "LEFT $path: its branch $branch is not one of this sweep"
        continue
      elif [ -n "$base" ] && [ "$head" = "$base" ]; then
        # no upstream and no commit of its own, so -d could refuse it for nothing
        flag="-D"
      else
        remote="$(git -C "$main" ls-remote origin "refs/heads/$branch" 2>/dev/null)" || {
          echo "LEFT $path: could not ask origin for $branch"
          continue
        }
        if [ "${remote%%[[:space:]]*}" != "$head" ]; then
          echo "LEFT $path: $branch is not on origin at this commit"
          continue
        fi
        prs="$(cd "$main" && gh pr list --head "$branch" --state open --json number 2>/dev/null)" || {
          echo "LEFT $path: could not ask for the open pull request of $branch"
          continue
        }
        case "$prs" in
          *'"number"'*) flag="-d" ;;
          *)
            echo "LEFT $path: $branch has no open pull request"
            continue
            ;;
        esac
      fi
      if ! git -C "$main" worktree remove "$path" 2>/dev/null; then
        echo "LEFT $path: git worktree remove refused it"
        continue
      fi
      echo "REMOVED $path"
      [ -n "$flag" ] || continue
      if [ "$flag" = -D ] && [ "$(git -C "$main" rev-parse "refs/heads/$branch")" != "$base" ]; then
        echo "LEFT branch $branch: it got a commit after the check"
        continue
      fi
      git -C "$main" branch "$flag" "$branch" >/dev/null 2>&1 ||
        echo "LEFT branch $branch: git branch $flag refused it"
    done 3< <(sweep_worktrees)
    ;;

  *) usage ;;
esac
