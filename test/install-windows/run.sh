#!/usr/bin/env bash
#
# Harness for what install.sh and install-opinionated-rules.sh leave in a home on Windows: links,
# junctions or copies. Every case gets its own HOME and its own copy of the repo to install from,
# under runs/<timestamp>/<case>/, and leaves them there to inspect.
#
# Usage:
#   bash test/install-windows/run.sh [case ...]
#
# Needs Git Bash and pwsh. Exits non-zero if any case failed.

set -uo pipefail

HARNESS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd "${HARNESS_DIR}/../.." && pwd -P)"
RUNS="${HARNESS_DIR}/runs/$(date +%Y%m%d-%H%M%S)"
CASE_ROOT=""
SOURCE=""
FAILS=0
OUT=""

for tool in cygpath pwsh; do
  command -v "$tool" >/dev/null || { echo "harness: needs Git Bash on Windows with pwsh, found no $tool" >&2; exit 2; }
done

# a git hook passes these on, and they would point the copies at the real repo
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars | grep -v CONFIG_)
unset CDPATH CLAUDE_CONFIG_DIR
export GIT_CEILING_DIRECTORIES="$RUNS"

SKILLS=()
for entry in "$REPO"/skills/*/; do
  entry="${entry%/}"
  SKILLS+=("${entry##*/}")
done
RULES=()
for entry in "$REPO"/rules/*.md; do
  RULES+=("${entry##*/}")
done

fail() {
  echo "FAIL: $*"
  FAILS=$((FAILS + 1))
}

# the installers record every run in the .git of the repo they run from, so a case gets a copy
new_source() {
  SOURCE="${CASE_ROOT:?}/repo"
  mkdir -p "$SOURCE"
  (cd "$REPO" && tar -cf - .gitattributes install.sh install-opinionated-rules.sh lib skills rules) |
    (cd "$SOURCE" && tar -xf -)
  git -c init.defaultBranch=main init -q --template= "$SOURCE"
  [ "$(cd "$(git -C "$SOURCE" rev-parse --show-toplevel)" && pwd -P)" = "$(cd "$SOURCE" && pwd -P)" ]
  git -C "$SOURCE" add -A
  git -C "$SOURCE" -c user.name=harness -c user.email=harness@example.invalid commit -qm snapshot
}

# a failing installer gets recorded instead of ending the case
run_installer() {
  local script="$1" rc=0
  shift
  echo "\$ ./$script${*:+ $*}"
  OUT="$(cd "$SOURCE" && "./$script" "$@" 2>&1)" || rc=$?
  printf '%s\n' "$OUT" | sed 's/^/    /'
  if [ "$rc" -ne 0 ]; then fail "./$script${*:+ $*} exited with $rc"; fi
}

out_has() {
  if [[ "$OUT" != *"$1"* ]]; then fail "output lacks: $1"; fi
}

out_lacks() {
  if [[ "$OUT" == *"$1"* ]]; then fail "output has: $1"; fi
}

# MSYS reads a junction as a symlink too
expect_links() {
  local dir="$1" name
  shift
  for name in "$@"; do
    if [ ! -L "$dir/$name" ]; then fail "$dir/$name is not a link"; fi
  done
}

expect_copies() {
  local dir="$1" name
  shift
  for name in "$@"; do
    if [ -L "$dir/$name" ] || [ ! -e "$dir/$name" ]; then fail "$dir/$name is not a copy"; fi
  done
}

expect_absent() {
  if [ -e "$1/$2" ] || [ -L "$1/$2" ]; then fail "$1/$2 still exists"; fi
}

# one "<LinkType or none> <name>" line per entry; pwsh ends lines with CRLF
kinds() {
  KINDS_DIR="$(cygpath -w "$1")" pwsh -NoProfile -Command \
    'Get-ChildItem -Force -LiteralPath $env:KINDS_DIR | ForEach-Object { "{0} {1}" -f ($_.LinkType ?? "none"), $_.Name }' |
    tr -d '\r'
}

print_kinds() {
  local lines
  if ! lines="$(kinds "$2")"; then
    fail "could not list $2"
    return 0
  fi
  echo "$1 ($2):"
  awk 'NF { n[$1]++ } $1 == "none" { print "  not a link: " $2 } END { for (k in n) print "  " k ": " n[k] }' <<<"$lines"
}

# copies: a re-run over rule copies skips each one and warns, by design
expect_no_changes() {
  local verbs='link|relink|prune|remove|skip' hits
  if [ "${2:-}" = copies ]; then verbs='link|relink|prune|remove'; fi
  hits="$(grep -E "^  ($verbs) " <<<"$OUT" || true)"
  if [ -n "$hits" ]; then fail "$1 changed entries:"$'\n'"$hits"; fi
  if [ "${2:-}" != copies ] && [[ "$OUT" == *"held by entries this script does not own"* ]]; then
    fail "$1 found entries it does not own"
  fi
}

case_links() {
  run_installer install.sh
  expect_links "$HOME/.agents/skills" "${SKILLS[@]}"
  expect_links "$HOME/.claude/skills" "${SKILLS[@]}"
  out_lacks "copies instead of linking"
  print_kinds "skills, agents layer" "$HOME/.agents/skills"
  print_kinds "skills, Claude layer" "$HOME/.claude/skills"

  run_installer install-opinionated-rules.sh
  expect_links "$HOME/.agents/rules" "${RULES[@]}"
  expect_links "$HOME/.claude/rules" "${RULES[@]}"
  out_lacks "copies instead of linking"
  print_kinds "rules, agents layer" "$HOME/.agents/rules"
  print_kinds "rules, Claude layer" "$HOME/.claude/rules"

  run_installer install.sh
  expect_no_changes "skills re-run"
  expect_links "$HOME/.agents/skills" "${SKILLS[@]}"
  expect_links "$HOME/.claude/skills" "${SKILLS[@]}"
  run_installer install-opinionated-rules.sh
  expect_no_changes "rules re-run"
}

case_force() {
  local name
  mkdir -p "$HOME/.agents/skills" "$HOME/.claude/skills"
  for name in "${SKILLS[@]}"; do
    cp -R "$SOURCE/skills/$name" "$HOME/.agents/skills/$name"
    cp -R "$SOURCE/skills/$name" "$HOME/.claude/skills/$name"
  done
  expect_copies "$HOME/.agents/skills" "${SKILLS[@]}"
  expect_copies "$HOME/.claude/skills" "${SKILLS[@]}"

  run_installer install.sh --force
  expect_links "$HOME/.agents/skills" "${SKILLS[@]}"
  expect_links "$HOME/.claude/skills" "${SKILLS[@]}"
  out_lacks "copies instead of linking"
  print_kinds "skills, agents layer" "$HOME/.agents/skills"
  print_kinds "skills, Claude layer" "$HOME/.claude/skills"
}

case_no_native_symlinks() {
  local shim="$CASE_ROOT/bin" log="$CASE_ROOT/ln.log" real_ln dir lines others
  echo "MSYS=${MSYS-<unset>}"
  # a global nativestrict would make the shim refuse the installer's last ln -s too
  unset MSYS

  # fails the nativestrict attempt like a machine without Developer Mode, turns every
  # other ln -s into a copy
  real_ln="$(command -v ln)"
  mkdir -p "$shim"
  cat >"$shim/ln" <<EOF
#!/usr/bin/env bash
case "\${MSYS:-}" in *nativestrict*) echo "refused \$*" >>"$log"; exit 1 ;; esac
echo "passed \$*" >>"$log"
MSYS=winsymlinks:deepcopy exec "$real_ln" "\$@"
EOF
  chmod +x "$shim/ln"
  export PATH="$shim:$PATH"

  run_installer install.sh
  grep -q '^refused ' "$log" || fail "the ln shim never refused a nativestrict call"
  expect_links "$HOME/.agents/skills" "${SKILLS[@]}"
  expect_links "$HOME/.claude/skills" "${SKILLS[@]}"
  for dir in "$HOME/.agents/skills" "$HOME/.claude/skills"; do
    lines="$(kinds "$dir")" || fail "could not list $dir"
    others="$(grep -v '^Junction ' <<<"$lines" || true)"
    if [ -n "$others" ]; then fail "not junctions in $dir:"$'\n'"$others"; fi
  done
  out_lacks "copies instead of linking"

  run_installer install-opinionated-rules.sh
  expect_copies "$HOME/.agents/rules" "${RULES[@]}"
  expect_copies "$HOME/.claude/rules" "${RULES[@]}"
  out_has "Warning: this environment copies instead of linking"
  out_has "links to single files like these need Developer Mode"
  print_kinds "skills, agents layer" "$HOME/.agents/skills"
  print_kinds "skills, Claude layer" "$HOME/.claude/skills"
  print_kinds "rules, agents layer" "$HOME/.agents/rules"
  print_kinds "rules, Claude layer" "$HOME/.claude/rules"

  run_installer install.sh
  expect_no_changes "skills re-run, no native symlinks"
  run_installer install-opinionated-rules.sh
  expect_no_changes "rules re-run, no native symlinks" copies

  echo "ln calls:"
  cat "$log" 2>/dev/null || echo "(none)"
}

case_exclude() {
  local name="${SKILLS[0]}"

  run_installer install.sh
  run_installer install.sh --exclude "$name"
  expect_absent "$HOME/.agents/skills" "$name"
  expect_absent "$HOME/.claude/skills" "$name"
  grep -qx "$name" "$HOME/.agents/excluded-skills" || fail "$name is missing from excluded-skills"

  run_installer install.sh
  expect_absent "$HOME/.agents/skills" "$name"
  expect_absent "$HOME/.claude/skills" "$name"
  if grep -Eq "^  (link|relink) +$name\$" <<<"$OUT"; then fail "the plain re-run linked $name again"; fi
}

cases=("$@")
[ $# -gt 0 ] || mapfile -t cases < <(declare -F | sed -n 's/^declare -f case_//p')
failed=0
for c in "${cases[@]}"; do
  echo "== $c"
  # not the condition of an if, where bash would ignore the set -e
  (
    set -e
    CASE_ROOT="$RUNS/$c"
    HOME="$CASE_ROOT/home"
    export HOME
    mkdir -p "$HOME"
    echo "HOME=$HOME"
    new_source
    "case_$c"
    if [ "$FAILS" -gt 0 ]; then
      echo "$FAILS check(s) failed"
      exit 1
    fi
  )
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "PASS $c"
  else
    echo "FAIL $c"
    failed=1
  fi
done
exit "$failed"
