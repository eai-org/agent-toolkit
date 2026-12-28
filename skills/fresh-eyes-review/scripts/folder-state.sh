#!/usr/bin/env bash
#
# Prints the state of a folder: its files with time and size, and in a git repo also its branch,
# commit, refs, worktrees, config and index. `diff` of two outputs shows what changed in these; hooks
# and the modes of files, for example, are not among them.
#
# Usage: folder-state.sh <folder>

set -euo pipefail

# GIT_CONFIG_* stays, since it can hold the `safe.directory` that git needs to read this repo
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars | grep -v '^GIT_CONFIG_') CDPATH
cd "$1"
export GIT_OPTIONAL_LOCKS=0

if git rev-parse --git-dir >/dev/null 2>&1; then
  # fails in a folder that holds a bare repo and its worktrees
  git status -sb || true
  echo "HEAD $(git rev-parse -q --verify HEAD || true)"
  git for-each-ref
  git worktree list
  git config --local --list
  echo "index $(git ls-files --stage | git hash-object --stdin)"
fi

# not `stat`: its options differ between Linux and macOS, and perl is faster on large folders
find . -name .git -prune -o \( -type f -o -type l \) -print0 |
  perl -0ne 'chomp; my @s = lstat; print "$_ $s[9] $s[7]\n"' | LC_ALL=C sort
