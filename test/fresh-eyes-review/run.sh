#!/usr/bin/env bash
#
# Harness for skills/fresh-eyes-review/scripts/. Every case builds its own throwaway repo outside
# this one and runs in a subshell; it passes when its last command does.
#
# Usage:
#   bash test/fresh-eyes-review/run.sh [case ...]
#
# Exits non-zero if any case failed.

set -u

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../skills/fresh-eyes-review/scripts" && pwd -P)"
# a git hook passes these on, and they would point the cases at the real repo
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
RUNS="$(mktemp -d "${TMPDIR:-/tmp}/fresh-eyes-review.XXXXXX")" || exit 1
RUNS="$(cd "$RUNS" && pwd -P)"
trap 'rm -rf "${RUNS:?}"' EXIT
# in Git Bash ln -s copies without this, and git makes no links
case "$(uname -s)" in MINGW* | MSYS*) export MSYS=winsymlinks:nativestrict ;; esac
export GIT_CEILING_DIRECTORIES="$RUNS" GIT_CONFIG_GLOBAL="$RUNS/gitconfig" GIT_CONFIG_NOSYSTEM=1
cat >"$GIT_CONFIG_GLOBAL" <<'CONFIG'
[user]
	name = t
	email = t@example.invalid
[init]
	defaultBranch = main
[apply]
	whitespace = error
CONFIG

copy() { "$SCRIPTS/copy-repo.sh" "$@"; }
state() { "$SCRIPTS/folder-state.sh" "$1"; }

# a repo with one commit, in the current folder
new_repo() {
  git init -q repo && cd repo || exit 1
  printf 'a\nb\nc\nd\ne\nf\ng\nh\n' >partly
  echo old >gone
  echo same >'old name'
  echo '*.log' >.gitignore
  git add . && git commit -qm one || exit 1
}

# every kind of uncommitted work
edit_repo() {
  printf 'A\nb\nc\nd\ne\nf\ng\nh\n' >partly && git add partly
  printf 'A\nb\nc\nd\ne\nf\ng\nH\n' >partly
  rm gone
  git mv 'old name' 'new name'
  echo 'staged ' >added && git add added
  mkdir -p 'a dir' && printf '#!/bin/sh\n' >'a dir/run me' && chmod +x 'a dir/run me'
  ln -s partly link
  ln -s nowhere 'broken link'
  printf 'bin\0ary\n' | tee 'staged binary' >binary && git add 'staged binary'
  echo ignored >x.log
}

same_change() {
  cmp <(git -C "$1" status --porcelain -uall) <(git -C "$2" status --porcelain -uall) &&
    cmp <(git -C "$1" diff --binary HEAD) <(git -C "$2" diff --binary HEAD) &&
    cmp <(git -C "$1" diff --binary --cached) <(git -C "$2" diff --binary --cached)
}

case_uncommitted() {
  new_repo && edit_repo && copy . ../copy && same_change . ../copy &&
    [ -x '../copy/a dir/run me' ] && [ "$(readlink ../copy/link)" = partly ] &&
    cmp binary ../copy/binary && [ ! -e ../copy/x.log ]
}

case_ignored() {
  new_repo && copy . ../copy >../out && [ "$(cat ../out)" = "$(git rev-parse HEAD)" ] && echo x >x.log &&
    mkdir gen && touch gen/{1..30}.log && copy . ../copy2 | grep -qx 'ignored by git, not in the copy: gen/, x.log' &&
    cp gen/* . && copy . ../copy3 HEAD | grep -q '^ignored by git, not in the copy: .* and 12 more$'
}

case_link_replaces_folder() {
  new_repo && mkdir -p in/d real && echo 1 | tee in/d/f >real/f && git add . && git commit -qm dirs && rm -r in/d && ln -s ../real in/d &&
    copy . ../copy && same_change . ../copy && [ "$(readlink ../copy/in/d)" = ../real ]
}

case_unreadable_file() {
  new_repo && echo x >unreadable && echo y >zz && chmod 000 unreadable || return 1
  [ -r unreadable ] || # root can read it
    { copy . ../copy | grep -qx 'only the project shows: ?? unreadable' && [ -e ../copy/zz ]; }
}

case_repo_settings() {
  new_repo && git config core.quotePath false && git config status.renames false && echo x >é && git mv gone moved &&
    ! copy . ../copy | grep 'only the'
}

case_clean() { new_repo && copy . ../copy && same_change . ../copy && [ -z "$(git -C ../copy status --porcelain)" ]; }

case_commit() {
  new_repo && git switch -qc other && echo two >two && git add two && git commit -qm two &&
    sha="$(git rev-parse HEAD)" && git switch -q main && git branch -qD other && edit_repo &&
    [ "$(copy . ../copy "$sha" | head -1)" = "$sha" ] && [ -f ../copy/two ] && [ -z "$(git -C ../copy status --porcelain)" ]
}

case_worktree_subfolder() {
  new_repo && mkdir sub && echo x >sub/x && git add sub && git commit -qm sub &&
    git worktree add -q ../tree -b tree && cd ../tree && edit_repo &&
    copy sub ../copy && same_change . ../copy && [ -d ../copy/.git ]
}

case_refs() {
  new_repo && git update-ref refs/remotes/origin/main HEAD && git tag v1 && copy . ../copy &&
    [ "$(git -C ../copy rev-parse origin/main v1)" = "$(git rev-parse origin/main v1)" ]
}

case_refs_elsewhere() {
  new_repo && git switch -qc ahead && git commit -q --allow-empty -m ahead && git update-ref refs/remotes/origin/main HEAD &&
    git switch -q --orphan elsewhere && git commit -q --allow-empty -m elsewhere && git tag v2 && git switch -q main && git branch -qD ahead &&
    copy . ../copy >../out && [ "$(git -C ../copy rev-parse origin/main main)" = "$(git rev-parse origin/main main)" ] &&
    ! git -C ../copy cat-file -e "$(git rev-parse v2)" && grep -qx 'branches, tags and other refs that are only in the project: 2' ../out
}

case_refs_default_branch() {
  new_repo && git switch -qc ahead && git commit -q --allow-empty -m ahead && git update-ref refs/remotes/origin/trunk HEAD &&
    git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk && git switch -q main && git branch -qD ahead &&
    copy . ../copy && [ "$(git -C ../copy rev-parse origin/trunk)" = "$(git rev-parse origin/trunk)" ]
}

case_isolated() {
  new_repo && git remote add origin "$PWD" && printf '#!/bin/sh\ntouch "%s/ran"\n' "$PWD" >.git/hooks/pre-commit &&
    chmod +x .git/hooks/pre-commit && cp "$GIT_CONFIG_GLOBAL" ../gitconfig && export GIT_CONFIG_GLOBAL="$PWD/../gitconfig" &&
    git config --global core.hooksPath "$PWD/.git/hooks" && git config --global commit.gpgsign true &&
    git config --global gpg.program false && edit_repo &&
    state . >../before && copy . ../copy && cp -R ../copy ../probe && cd ../probe &&
    git add -A && git commit -qm probe && ! git push -q origin HEAD:main 2>/dev/null &&
    cd ../repo && [ ! -e ran ] && state . | cmp - ../before
}

case_borrowed_objects() {
  new_repo && cd .. && git clone -q --shared repo borrower && copy borrower copy &&
    [ ! -e copy/.git/objects/info/alternates ] && rm -rf repo && git -C copy fsck --no-dangling
}

case_shallow() {
  new_repo && git commit -q --allow-empty -m two && cd .. && git clone -q --depth 1 "file://$PWD/repo" shallow &&
    copy shallow copy && git -C copy log --oneline | wc -l | grep -qw 1
}

case_repo_inside() {
  new_repo && git init -q inner && git -C inner commit -q --allow-empty -m inner && echo y >inner/y &&
    copy . ../copy >../out && [ ! -e ../copy/inner/y ] && grep -q 'only the project shows: ?? inner/' ../out
}

case_submodule() {
  git init -q lib && git -C lib commit -q --allow-empty -m lib && new_repo &&
    git -c protocol.file.allow=always submodule --quiet add ../lib lib && git commit -qm lib && edit_repo &&
    copy . ../copy >../out && same_change . ../copy && [ "$(tail -1 ../out)" = "submodule, an empty folder in the copy: lib" ] && ! grep 'only the' ../out &&
    git -C lib commit -q --allow-empty -m two && copy . ../copy2 | grep -qx 'only the project shows:  M lib'
}

case_no_file_modes() {
  new_repo && git config core.fileMode false && chmod +x partly && copy . ../copy && same_change . ../copy
}

case_staged() {
  new_repo && edit_repo && echo x >later && git add -N later && copy . ../copy --staged && [ ! -e ../copy/later ] && [ ! -e ../copy/binary ] && [ -e ../copy/gone ] &&
    cmp <(git diff --binary --cached) <(git -C ../copy diff --binary --cached) &&
    [ -z "$(git -C ../copy diff HEAD --name-only -- gone; git -C ../copy diff --name-only)" ]
}

# git gives the hook of these commits an index of its own
case_staged_in_hook() {
  new_repo && printf '#!/bin/sh\n"%s" . "../copy$N" --staged\n' "$SCRIPTS/copy-repo.sh" >.git/hooks/pre-commit && chmod +x .git/hooks/pre-commit &&
    echo all >>partly && N=1 git commit -qam all && [ "$(tail -1 ../copy1/partly)" = all ] &&
    ln -s repo ../link && cd ../link && echo path >>partly && N=2 git commit -qm path partly && [ "$(tail -1 ../copy2/partly)" = path ]
}

case_branch_named_all() {
  new_repo && git branch all && edit_repo && copy . ../copy all && [ -z "$(git -C ../copy status --porcelain)" ]
}

case_commits_without_ref() {
  new_repo && base="$(git commit-tree -m base "HEAD^{tree}")" && commit="$(git commit-tree -m commit "HEAD^{tree}")" &&
    copy . ../copy "$commit" "$base" && git -C ../copy diff "$base" "$commit"
}

case_object_format() {
  new_repo && GIT_DEFAULT_HASH=sha256 copy . ../copy && same_change . ../copy &&
    git init -q --object-format=sha256 ../other && cd ../other && echo x >x && git add x && git commit -qm x &&
    copy . ../copy2 && same_change . ../copy2
}

case_links_out() {
  new_repo && mkdir -p ../real a/b && ln -s "$RUNS" 'a link' && ln -s ../../../real a/b/out && ln -s ../../partly a/b/in && ln -s ../ a/top && ln -s ./../partly a/dot &&
    ln -s ./../real dot && git add . && git commit -qm links && ln -s "$PWD/../real" untracked && ln -s .. up &&
    for args in '' HEAD --staged; do copy . "../copy$args" $args || return 1; done >../out &&
    [ "$(cd .. && find copy* -type l | LC_ALL=C sort | tr '\n' ' ')" = "copy--staged/a/b/in copy--staged/a/dot copy--staged/a/top copy/a/b/in copy/a/dot copy/a/top copyHEAD/a/b/in copyHEAD/a/dot copyHEAD/a/top " ] &&
    [ "$(grep -c '^link that leads out, not in the copy ' ../out)" = 11 ] && [ -L untracked ] || { cat ../out && return 1; }
}

# git hides these local edits, and files outside a sparse checkout
case_hidden() {
  new_repo && mkdir in out && echo x >in/x && echo x >out/x && git add . && git commit -qm dirs &&
    git update-index --skip-worktree partly && git update-index --assume-unchanged gone && echo secret | tee partly >gone &&
    copy . ../copy && [ -z "$(git -C ../copy status --porcelain)" ] && ! grep -r secret ../copy &&
    git update-index --no-skip-worktree partly && git update-index --no-assume-unchanged gone && git checkout -q . &&
    git sparse-checkout set in && [ ! -e out ] && echo y >in/x && copy . ../copy2 && same_change . ../copy2 && [ -e ../copy2/out/x ]
}

case_line_ends() {
  new_repo && git config core.autocrlf true && printf 'a\r\n' >crlf && git add crlf && git commit -qm crlf && touch crlf &&
    echo x >>partly && copy . ../copy && same_change . ../copy
}

# the setting comes from an include that holds only for the folder of the real repo
case_line_ends_include_if() {
  new_repo && printf '[core]\n\tautocrlf = true\n' >../crlf.config && cp "$GIT_CONFIG_GLOBAL" ../global &&
    GIT_CONFIG_GLOBAL="$(cd .. && pwd -P)/global" && top="$(git rev-parse --show-toplevel)" &&
    git config --global "includeIf.gitdir:$top/.path" "${top%/*}/crlf.config" &&
    [ "$(git config core.autocrlf)" = true ] && printf 'a\r\n' >crlf && git add crlf && git commit -qm crlf && touch crlf &&
    copy . ../copy && same_change . ../copy && copy . ../copy2 --staged && [ "$(wc -c <../copy2/crlf)" -eq 3 ]
}

case_conflict() {
  new_repo && git switch -qc other && echo x >gone && git commit -qam other && git switch -q main && echo y >gone && git commit -qam main &&
    ! git merge -q other && echo z >gone && copy . ../copy && [ "$(cat ../copy/gone)" = z ] && [ "$(git -C ../copy status --porcelain)" = " M gone" ]
}

case_filter() {
  new_repo && echo '*.bin filter=git-crypt diff=git-crypt' >.gitattributes && git add . && git commit -qm filter &&
    copy . ../copy HEAD | grep -q 'git filter' && copy . ../copy2 --staged | grep -q 'git filter' && ! copy . ../copy3 | grep 'git filter'
}

case_cdpath() { new_repo && edit_repo && cd .. && export CDPATH="$PWD" && copy repo copy && same_change repo copy; }

case_from_hook() {
  new_repo && edit_repo && cd .. && git init -q real && cd real && echo r >r && git add r && git commit -qm real &&
    state . >../before && export GIT_DIR="$PWD/.git" GIT_INDEX_FILE="$PWD/.git/index" GIT_WORK_TREE="$PWD" &&
    copy ../repo ../copy && state ../copy >../copy.state && unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE &&
    same_change ../repo ../copy && grep -q ' added$' ../copy.state && state . | cmp - ../before
}

case_no_overwrite() { new_repo && mkdir ../copy && ! copy . ../copy 2>/dev/null && [ -z "$(ls -A ../copy)" ]; }

# one line per change that the state must show
case_state() {
  new_repo && edit_repo && state . >../before && state . | cmp - ../before || return 1
  local change
  while IFS= read -r change; do
    eval "$change" || return 1
    if state . | cmp -s - ../before; then echo "not shown: $change"; return 1; fi
    state . >../before
  done <<'CHANGES'
echo new >new.log
echo longer >x.log
rm new.log
git update-index --cacheinfo "100644,$(echo other | git hash-object -w --stdin),partly"
git tag t
git config some.key value
git worktree add -q ../extra
git commit -qm commit
CHANGES
}

# git reads a repo of another user only with `safe.directory`, which can come from the environment
case_safe_directory() {
  new_repo && mkdir ../hooks && printf '#!/bin/sh\ntouch "%s/ran"\n' "$PWD" | tee ../hooks/post-checkout >../hooks/reference-transaction &&
    chmod +x ../hooks/* && cp "$GIT_CONFIG_GLOBAL" ../global && export GIT_CONFIG_GLOBAL="$PWD/../global" &&
    git config --global safe.directory "$(cd .. && pwd -P)/copy" && export GIT_TEST_ASSUME_DIFFERENT_OWNER=1 && ! git status 2>/dev/null &&
    export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$PWD" GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1="$PWD/../hooks" &&
    state . | grep -q '^HEAD .' && copy . ../copy HEAD && [ -e ../copy/partly ] && [ ! -e ran ]
}

case_state_bare_with_worktrees() {
  new_repo && cd .. && git clone -q --bare repo all/.bare && cd all && echo 'gitdir: ./.bare' >.git && git worktree add -q tree main &&
    ! git status 2>/dev/null && state . | grep -q '^\./tree/partly '
}

case_state_no_repo() { mkdir plain && echo x >plain/x && state plain | grep -q '^./x '; }

fail=0
# shellcheck disable=SC2068
for c in ${@:-$(declare -F | sed -n 's/^declare -f case_//p')}; do
  mkdir "$RUNS/$c"
  if (cd "$RUNS/$c" && "case_$c") >"$RUNS/$c.log" 2>&1; then
    echo "PASS $c"
  else
    echo "FAIL $c"
    sed 's/^/  /' "$RUNS/$c.log"
    fail=1
  fi
done
exit "$fail"
