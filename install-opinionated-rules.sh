#!/usr/bin/env bash
#
# Symlink every rule from this repo into agent config directories, in two
# layers:
#
#   1. the agent-neutral dir (default: ~/.agents/rules) gets one link per
#      rule file, pointing into this repo;
#   2. the agent's own rules dir (default: ~/.claude/rules) gets links
#      pointing at the corresponding agent-neutral entries.
#
# The rules are the toolkit's opinionated layer — always-on behavior
# policies. Skills never depend on them; installing rules is a deliberate
# opt-in, which is why this lives apart from ./install.sh (skills).
#
# Each rule (rules/*.md) is linked individually, so you can also link just
# the ones you want by hand instead of running this.
#
# Re-running converges: correct links are left alone, links owned by this
# repo that point elsewhere (e.g. the old direct layout) are re-pointed, and
# broken links owned by this repo are pruned. To wire up another agent, run
# again with its --rules-dir.
#
# Usage:
#   ./install-opinionated-rules.sh [options]
#
# Options:
#   --agents-dir DIR   Agent-neutral directory   (default: ~/.agents)
#   --rules-dir DIR    Agent's rules directory   (default: ~/.claude/rules)
#   --force            Overwrite real files/dirs and foreign symlinks
#   --no-auto-update   Do not register the daily self-update hook (persists)
#   --auto-update      Register it again after --no-auto-update
#   -h, --help         Show this help
#
# When Claude Code is detected, this also registers a hook that fast-forwards
# this clone once a day and re-runs the installers: docs/auto-update.md.

set -euo pipefail

# With an exported CDPATH, cd to a relative path can end up elsewhere.
unset CDPATH

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_DIR_LOGICAL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

. "${REPO_DIR}/lib/install-utils.sh"

AGENTS_DIR="${HOME}/.agents"
RULES_DIR="${HOME}/.claude/rules"
FORCE=0
AUTO_UPDATE=""
SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
TARGET_FLAG=--rules-dir

usage() {
  cat <<'EOF'
Symlink every rule from this repo into agent config directories, in two
layers:

  1. the agent-neutral dir (default: ~/.agents/rules) gets one link per
     rule file, pointing into this repo;
  2. the agent's own rules dir (default: ~/.claude/rules) gets links
     pointing at the corresponding agent-neutral entries.

The rules are the toolkit's opinionated layer — always-on behavior
policies. Skills never depend on them; installing rules is a deliberate
opt-in, which is why this lives apart from ./install.sh (skills).

Each rule (rules/*.md) is linked individually, so you can also link just
the ones you want by hand instead of running this.

Re-running converges: correct links are left alone, links owned by this
repo that point elsewhere (e.g. the old direct layout) are re-pointed, and
broken links owned by this repo are pruned. To wire up another agent, run
again with its --rules-dir.

Usage:
  ./install-opinionated-rules.sh [options]

Options:
  --agents-dir DIR   Agent-neutral directory   (default: ~/.agents)
  --rules-dir DIR    Agent's rules directory   (default: ~/.claude/rules)
  --force            Overwrite real files/dirs and foreign symlinks
  --no-auto-update   Do not register the daily self-update hook (persists)
  --auto-update      Register it again after --no-auto-update
  -h, --help         Show this help

When Claude Code is detected, this also registers a hook that fast-forwards
this clone once a day and re-runs the installers: docs/auto-update.md.
EOF
  exit "${1:-0}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --agents-dir) require_dir "$@"; AGENTS_DIR="$2"; shift 2 ;;
    --rules-dir)  require_dir "$@"; RULES_DIR="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --no-auto-update) AUTO_UPDATE=off; shift ;;
    --auto-update) AUTO_UPDATE=on; shift ;;
    -h|--help) usage 0 ;;
    *) echo "Unknown option: $1" >&2; usage 1 ;;
  esac
done

resolve_agents_dir

# Phase 1: populate the agent-neutral dir with links into the repo.
# Pruning the agents dir first breaks downstream agent links for removed
# items, so the phase-2 prune can catch them in the same run.
echo "Agents dir -> ${AGENTS_DIR}/rules"
mkdir -p "${AGENTS_DIR}/rules"
# Links here would point at themselves, and --force would delete the real rules first.
if [ "${AGENTS_DIR}/rules" -ef "${REPO_DIR}/rules" ]; then
  echo "  ok     (this is the repo's own rules dir: every rule is there already)"
else
  prune_dir "${AGENTS_DIR}/rules"
  begin_phase
  for rule in "${REPO_DIR}"/rules/*.md; do
    [ -e "$rule" ] || continue
    link_one "$rule" "${AGENTS_DIR}/rules"
  done
  end_phase
fi

# Phase 2: populate the agent's dir with links to the agent-neutral entries.
# Skipped entirely when the agent dir IS the agent-neutral dir: linking a dir
# onto itself would turn every entry into a self-referential symlink.
# Entries phase 1 could not provide (e.g. a foreign broken symlink holding the
# name) are skipped too, so no dangling chain links are created.
echo "Rules -> ${RULES_DIR}"
mkdir -p "$RULES_DIR"
TARGET_DIR="$(cd "$RULES_DIR" && pwd -P)"
if [ "$RULES_DIR" -ef "${AGENTS_DIR}/rules" ]; then
  echo "  ok     (this is the agents dir itself; already populated)"
elif [ "$RULES_DIR" -ef "${REPO_DIR}/rules" ]; then
  echo "  ok     (this is the repo's own rules dir: every rule is there already)"
else
  prune_dir "$RULES_DIR"
  begin_phase
  for rule in "${REPO_DIR}"/rules/*.md; do
    [ -e "$rule" ] || continue
    src="${AGENTS_DIR}/rules/$(basename "$rule")"
    if [ ! -e "$src" ]; then
      count_skip
      echo "  skip   $(basename "$rule") (no usable entry in agents dir)"
      continue
    fi
    link_one "$src" "$RULES_DIR"
  done
  end_phase
fi

report_install_health
finish_auto_update

echo "Done."
