#!/usr/bin/env bash
#
# Copies a git repo into a new folder for a reviewer to read, run and test in. The copy shares
# nothing with the repo: it has its own objects, no remote, no hooks and no signing.
#
# Usage: copy-repo.sh <repo> <new-folder> [<commit>]
#   With <commit>: that commit, checked out.
#   Without: HEAD, with everything uncommitted on top of it (staged work stays staged), except ignored
#   files. Submodules and repos inside the repo are empty folders.
# Prints the commit that is checked out; exit 1 when the copy could not be made.

set -euo pipefail

[ $# -ge 2 ] || { echo "usage: copy-repo.sh <repo> <new-folder> [<commit>]" >&2; exit 2; }
# git sets these for its hooks, and they would point every command below at the real repo
unset $(git rev-parse --local-env-vars)
export GIT_LFS_SKIP_SMUDGE=1

repo="$(git -C "$1" rev-parse --show-toplevel)"
commit="$(git -C "$repo" rev-parse --verify "${3:-HEAD}^{commit}")"
mkdir "$2"
copy="$(cd "$2" && pwd -P)"

git init -q "$copy"
in_copy() { git -C "$copy" "$@"; }
in_copy config core.hooksPath /dev/null
in_copy config commit.gpgsign false
in_copy config tag.gpgsign false
in_copy config maintenance.auto false
# false on a file system without modes, where every file would show as changed
in_copy config core.fileMode "$(git -C "$repo" config --type=bool core.fileMode || echo true)"
in_copy config user.name reviewer
in_copy config user.email reviewer@example.invalid
# the commit can be one that no ref reaches, such as a fetched pull request
in_copy fetch -q --no-write-fetch-head --update-head-ok --update-shallow \
  "$repo" '+refs/*:refs/*' "$commit"

if [ $# -ge 3 ]; then
  in_copy checkout -q --detach "$commit"
else
  in_copy update-ref --no-deref HEAD "$commit"
  in_copy read-tree HEAD
  git -C "$repo" diff-index -p --binary --cached HEAD | in_copy apply --cached --allow-empty
  # files as they are on disk; a deleted one is not there to copy
  cd "$repo"
  git ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' file; do
      if [ -f "$file" ] || [ -L "$file" ]; then printf '%s\0' "$file"
      elif [ -d "$file" ]; then mkdir -p "$copy/$file"; fi
    done | tar -cf - --null -T - | tar -xpf - -C "$copy"
fi
echo "$commit"
