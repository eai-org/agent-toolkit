#!/usr/bin/env bash
#
# Prints each finding of the reports that the last entry of this PR in the results file does not name.
#
# Usage: missing-findings.sh <folder made by prepare.sh> <results file>
# A finding is a heading such as `### R2.4` in <folder>/reports/*.md. Exit 1 when any is missing.

set -euo pipefail

# a run with `autoaccept` can have no reviewers
ls "$1"/reports/*.md >/dev/null 2>&1 || exit 0
number="$(python3 -Ic 'import json, sys; print(json.load(open(sys.argv[1]))["number"])' "$1/pr.json")"
found="$(sed -nE 's/^#+ +([A-Za-z][A-Za-z0-9]*\.[0-9]+).*/\1/p' "$1"/reports/*.md)"
entry="$(awk -v title="## #$number " '
  /^## #/ { mine = index($0, title) == 1; if (mine) entry = "" }
  mine { entry = entry $0 "\n" }
  END { printf "%s", entry }' "$2")"
missing=0
for id in $found; do
  grep -qwF "$id" <<<"$entry" || { echo "$id"; missing=1; }
done
exit "$missing"
