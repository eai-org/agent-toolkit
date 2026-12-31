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
# Of the branches and tags, it brings those that <commit> or <base> contains, and the main branch of
# origin and upstream: the others can be most of a repo with many remotes.
# Prints the commit that is checked out, then one line for each thing that the copy lacks or shows
# differently, such as a submodule, which is an empty folder. Exits non-zero without a usable copy.

set -euo pipefail

[ $# -ge 2 ] || { echo "usage: copy-repo.sh <repo> <new-folder> [--staged | <commit> [<base>]]" >&2; exit 2; }
index="${GIT_INDEX_FILE:-}"
# git sets these for its hooks, and they would point every command below at the real repo;
# GIT_CONFIG_* stays, since it can hold the `safe.directory` that git needs to read this repo
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars | grep -v '^GIT_CONFIG_') CDPATH
export GIT_LFS_SKIP_SMUDGE=1

what="${3:-}"
case "$what" in '' | --staged) rev=HEAD ;; *) rev="$what" ;; esac
repo="$(git -C "$1" rev-parse --show-toplevel)"
commit="$(git -C "$repo" rev-parse --verify "$rev^{commit}")"
base="$(git -C "$repo" rev-parse --verify "${4:-$commit}^{commit}")"
mkdir "$2"
copy="$(cd "$2" && pwd -P)"

# a repo of the other format cannot be fetched
git -c core.hooksPath=/dev/null init -q --object-format="$(git -C "$repo" rev-parse --show-object-format)" "$copy"
# what GIT_CONFIG_* sets, such as hooks, would win over the config of the copy
in_copy() { env -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS git -C "$copy" "$@"; }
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
refs() { git -C "$repo" for-each-ref --format='+%(refname):%(refname)' "$@"; }
# the commit can be one that no ref reaches, such as a fetched pull request; some versions of git before
# 2.48 check the owner of the repo here too, without GIT_CONFIG_*
{
  refs --merged "$commit" --merged "$base"
  refs refs/remotes/{origin,upstream}/{HEAD,main,master,develop,development}
  # the branch that HEAD points to can have any name
  git -C "$repo" for-each-ref --format='+%(symref):%(symref)' refs/remotes/{origin,upstream}/HEAD | sed '/^+:$/d'
  printf '%s\n' "$commit" "$base"
} | sort -u |
  in_copy fetch -q --stdin --no-write-fetch-head --update-head-ok --update-shallow \
    --upload-pack='git -c "safe.directory=*" upload-pack' "$repo"

if [ -n "$what" ] && [ "$what" != --staged ]; then
  in_copy checkout -q --detach "$commit"
else
  in_copy update-ref --no-deref HEAD "$commit"
  in_copy read-tree HEAD
  git_dir="$(git -C "$repo" rev-parse --absolute-git-dir)" only_staged=''
  if [ "$what" = --staged ]; then only_staged=--ita-invisible-in-index; fi
  # for a hook, `git commit -a` and `git commit <file>` put the work to commit in another index there
  if [ "$what" = --staged ] && [ "${index%/*}" -ef "$git_dir" ]; then index="${index##*/}"; else index=index; fi
  staged() { GIT_INDEX_FILE="$git_dir/$index" git -C "$repo" diff-index --cached $only_staged "$@" HEAD; }
  # a file in conflict has no patch, and `git apply` fails on an empty one
  if [ -n "$(staged --name-only --diff-filter=u)" ]; then
    staged -p --binary | in_copy apply --cached --whitespace=nowarn
  fi
fi
if [ "$what" = --staged ]; then in_copy checkout-index -a; fi

echo "$commit"
left=$(($(refs | wc -l) - $(in_copy for-each-ref | wc -l)))
[ "$left" -le 0 ] || echo "branches, tags and other refs that are only in the project: $left"
if [ -z "$what" ]; then
  # files as they are on disk; a deleted one is not there to copy, and one that tar cannot read shows
  # in the comparison below
  cd "$repo"
  git ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' file; do
      # git still lists the files of a folder that a link has replaced
      folder="$file"
      while [[ "$folder" = */* ]]; do folder="${folder%/*}"; [ ! -L "$folder" ] || continue 2; done
      if [ -f "$file" ] || [ -L "$file" ]; then printf '%s\0' "$file"
      elif [ -d "$file" ]; then mkdir -p "$copy/$file"; fi
    done | { tar -cf - --null -T - || true; } | tar -xpf - -C "$copy"
  # skip-worktree (S, sparse checkouts included) and assume-unchanged (lower case)
  git ls-files -v -z |
    while IFS= read -r -d '' entry; do
      case "$entry" in "S "* | [[:lower:]]" "*) printf '%s\0' "${entry:2}" ;; esac
    done | in_copy checkout-index -q -f -z --stdin
  # settings of the user or the repo that would show the same state in another way
  same='-c core.quotePath=true -c status.renames=false'
  # files, since a sandbox can keep `diff` from reading a pipe
  git --no-optional-locks $same status --porcelain -uall >"$copy/.git/status-project"
  in_copy $same status --porcelain -uall >"$copy/.git/status-copy"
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
# git can list a folder and also the files in it
git -C "$repo" ls-files --others --ignored --exclude-standard --directory | awk '
  folder && index($0, folder) == 1 { next }
  { if (/\/$/) folder = $0; if (++n <= 20) list = list (n > 1 ? ", " : "") $0 }
  END { if (n) print "ignored by git, not in the copy: " list (n > 20 ? " and " n - 20 " more" : "") }'
in_copy ls-files --stage | sed -n $'s/^160000 [^\t]*\t/submodule, an empty folder in the copy: /p'
