#!/usr/bin/env bash
#
# Copies a git repo into a new folder for a reviewer to read, run and test in. The copy shares
# nothing with the repo: it has its own objects, no remote, no hooks, no signing and no links
# that lead out of it.
#
# Usage: copy-repo.sh <repo> <new-folder> [--staged | <commit> [<base>]]
#   With <commit>: that commit, checked out. <base> is brought too, since no ref may reach it.
#   With --staged: HEAD and the staged work, without anything else.
#   With neither: HEAD, with everything uncommitted on top of it (staged work stays staged), except
#   ignored files and local edits that git was told to hide.
# Prints the commit that is checked out, then one line for each thing that the copy lacks or shows
# differently, such as a submodule, which is an empty folder. Exits non-zero without a usable copy.

set -euo pipefail

[ $# -ge 2 ] || { echo "usage: copy-repo.sh <repo> <new-folder> [--staged | <commit> [<base>]]" >&2; exit 2; }
index="${GIT_INDEX_FILE:-}"
# git sets these for its hooks, and they would point every command below at the real repo
unset $(git rev-parse --local-env-vars) CDPATH
export GIT_LFS_SKIP_SMUDGE=1

what="${3:-}"
case "$what" in '' | --staged) rev=HEAD ;; *) rev="$what" ;; esac
repo="$(git -C "$1" rev-parse --show-toplevel)"
commit="$(git -C "$repo" rev-parse --verify "$rev^{commit}")"
base="$(git -C "$repo" rev-parse --verify "${4:-$commit}^{commit}")"
mkdir "$2"
copy="$(cd "$2" && pwd -P)"

# a repo of the other format cannot be fetched
git init -q --object-format="$(git -C "$repo" rev-parse --show-object-format)" "$copy"
in_copy() { git -C "$copy" "$@"; }
in_copy config core.hooksPath /dev/null
in_copy config commit.gpgsign false
in_copy config tag.gpgsign false
in_copy config maintenance.auto false
in_copy config user.name reviewer
in_copy config user.email reviewer@example.invalid
# without these, files that nobody touched can show as changed
for key in core.fileMode core.autocrlf core.eol; do
  if value="$(git -C "$repo" config "$key")"; then in_copy config "$key" "$value"; fi
done
# the commit can be one that no ref reaches, such as a fetched pull request
in_copy fetch -q --no-write-fetch-head --update-head-ok --update-shallow \
  "$repo" '+refs/*:refs/*' "$commit" "$base"

if [ -n "$what" ] && [ "$what" != --staged ]; then
  in_copy checkout -q --detach "$commit"
else
  in_copy update-ref --no-deref HEAD "$commit"
  in_copy read-tree HEAD
  git_dir="$(git -C "$repo" rev-parse --absolute-git-dir)" only_staged=''
  if [ "$what" = --staged ]; then only_staged=--ita-invisible-in-index; fi
  # for a hook, `git commit -a` and `git commit <file>` put the work to commit in another index there
  if [ "$what" != --staged ] || [ "${index%/*}" != "$git_dir" ]; then index="$git_dir/index"; fi
  staged() { GIT_INDEX_FILE="$index" git -C "$repo" diff-index --cached $only_staged "$@" HEAD; }
  # a file in conflict has no patch, and `git apply` fails on an empty one
  if [ -n "$(staged --name-only --diff-filter=u)" ]; then
    staged -p --binary | in_copy apply --cached --whitespace=nowarn
  fi
fi
if [ "$what" = --staged ]; then in_copy checkout-index -a; fi

echo "$commit"
if [ -z "$what" ]; then
  # files as they are on disk; a deleted one is not there to copy
  cd "$repo"
  git ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' file; do
      if [ -f "$file" ] || [ -L "$file" ]; then printf '%s\0' "$file"
      elif [ -d "$file" ]; then mkdir -p "$copy/$file"; fi
    done | tar -cf - --null -T - | tar -xpf - -C "$copy"
  # skip-worktree (S, sparse checkouts included) and assume-unchanged (lower case)
  git ls-files -v -z |
    while IFS= read -r -d '' entry; do
      case "$entry" in "S "* | [[:lower:]]" "*) printf '%s\0' "${entry:2}" ;; esac
    done | in_copy checkout-index -q -f -z --stdin
  # files, since a sandbox can keep `diff` from reading a pipe
  git --no-optional-locks status --porcelain -uall >"$copy/.git/status-project"
  in_copy status --porcelain -uall >"$copy/.git/status-copy"
  { diff "$copy/.git/status-project" "$copy/.git/status-copy" || [ $? = 1 ]; } |
    sed -n -e 's/^< /only the project shows: /p' -e 's/^> /only the copy shows: /p'
fi
if [ -n "$what" ] && in_copy grep -q filter= -- '*.gitattributes'; then
  echo "files with a git filter can be as git stores them: a Git LFS file is only a pointer, a git-crypt file is encrypted"
fi
# writing through a link that leads out could change the real files
cd "$copy"
find . -path ./.git -prune -o -type l -print0 |
  while IFS= read -r -d '' link; do
    # each `../` at the start of the target takes one folder off the path of the link; one further
    # on is rare, and counts as leading out
    target="$(readlink "$link")/" path="${link#./}"
    while [[ "$target" = *//* ]]; do target="${target/\/\///}"; done
    while [[ "$target" = ./* || ( "$target" = ../* && "$path" = */* ) ]]; do
      [[ "$target" = ./* ]] || path="${path#*/}"
      target="${target#*/}"
    done
    case "$target" in
      /* | ../* | */../*) echo "link that leads out, not in the copy (if tracked, git shows it as deleted, and a checkout can bring it back): ${link#./} -> $(readlink "$link")"; rm "$link" ;;
    esac
  done
if [ -n "$(git -C "$repo" ls-files --others --ignored --exclude-standard --directory)" ]; then
  echo "files that git ignores, such as build output or local config, are not in the copy"
fi
in_copy ls-files --stage | sed -n $'s/^160000 [^\t]*\t/submodule, an empty folder in the copy: /p'
