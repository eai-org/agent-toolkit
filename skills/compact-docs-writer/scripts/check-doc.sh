#!/usr/bin/env bash
#
# Checks markdown files against the writing conventions a script can hold: prose lines longer
# than the .editorconfig max_line_length, counted in characters, and relative inline links
# (`[text](target)`; titles and reference-style links are not parsed) that do not resolve (links
# inside backtick spans are templates, not checked). Skipped for the length check:
# YAML frontmatter, fenced code, table rows, lines holding a URL or a link, and a line whose
# overflow starts inside a backtick span (a command stays on one line). No max_line_length
# applies → the length check is skipped. A CRLF file is checked as its LF form.
#
# Usage: check-doc.sh <file.md> [...]
#   CHECK_DOC_AS=<path>  check a single file as if it lived at <path> (a draft in a scratch dir:
#                        .editorconfig lookup uses <path>'s directory; a link resolves beside
#                        <path> or beside the draft, so a file new in the draft counts).
#   CHECK_DOC_DRAFT_LINKS=1  a link resolves only beside the draft, never beside <path>, so a
#                        file the draft removes fails even while <path>'s folder still holds it.
# One line per failure, `file:line: message`; exit 1 when any was found, 2 on usage errors.

set -u

[ $# -ge 1 ] || { echo "usage: check-doc.sh <file.md> [...]" >&2; exit 2; }
if [ -n "${CHECK_DOC_AS:-}" ] && [ $# -ne 1 ]; then
  echo "check-doc: CHECK_DOC_AS takes exactly one file" >&2; exit 2
fi

# ${#line} counts characters only under a UTF-8 locale; keep the inherited one when it already
# counts "é" as 1, else take the first name that does.
probe="é"
if [ "${#probe}" -ne 1 ]; then
  for loc in C.UTF-8 C.utf8 en_US.UTF-8 en_US.utf8 UTF-8; do
    { export LC_ALL="$loc"; } 2>/dev/null
    [ "${#probe}" -eq 1 ] && break
    unset LC_ALL
  done
fi

# Prints the max_line_length that applies to .md files, from the nearest .editorconfig upward
# (sections [*], [**], [*.md], [**.md] or a brace list naming md); stops at a file declaring
# root = true, and at a value that is no number (`off`, `unset`), which prints nothing.
max_line_length() {
  local dir="$1" cfg out
  while :; do
    cfg="$dir/.editorconfig"
    if [ -f "$cfg" ]; then
      out="$(awk '
        /^[[:space:]]*\[/ {
          s = $0; sub(/^[[:space:]]*\[/, "", s); sub(/\].*$/, "", s)
          on = (s == "*" || s == "**" || s == "*.md" || s == "**.md" || s ~ /[{,](\*\.)?md[,}]/); next
        }
        tolower($0) ~ /^[[:space:]]*root[[:space:]]*=[[:space:]]*true/ { root = 1 }
        on && tolower($0) ~ /^[[:space:]]*max_line_length[[:space:]]*=/ {
          v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); sub(/[[:space:]]*$/, "", v); val = tolower(v)
        }
        END { if (val != "") print (val ~ /^[0-9]+$/ ? val : "off"); if (root) print "root" }
      ' "$cfg")"
      case "$out" in
        root|off|off*root) return ;;
        *root) printf '%s\n' "${out%root}"; return ;;
        "") ;;
        *) printf '%s\n' "$out"; return ;;
      esac
    fi
    case "$dir" in /|.) return ;; esac
    dir="$(dirname "$dir")"
  done
}

# Sets `masked` to $1 with every code span, delimiters included, replaced by \x01 characters of
# equal count. A span closes on a backtick run of the same length as its opener; a run left
# unclosed is literal text.
mask_spans() {
  local s="$1" len="${#1}" i=0 j k run pad
  masked=""
  case "$s" in *\`*) ;; *) masked="$s"; return ;; esac
  while [ "$i" -lt "$len" ]; do
    if [ "${s:i:1}" != '`' ]; then masked+="${s:i:1}"; i=$((i + 1)); continue; fi
    run=0; while [ "${s:i+run:1}" = '`' ]; do run=$((run + 1)); done
    j=$((i + run))
    while [ "$j" -lt "$len" ]; do
      if [ "${s:j:1}" != '`' ]; then j=$((j + 1)); continue; fi
      k=0; while [ "${s:j+k:1}" = '`' ]; do k=$((k + 1)); done
      [ "$k" -eq "$run" ] && break
      j=$((j + k))
    done
    if [ "$j" -lt "$len" ]; then
      printf -v pad '%*s' $((j + run - i)) ''
      masked+="${pad// /$'\x01'}"; i=$((j + run))
    else
      masked+="${s:i:run}"; i=$((i + run))
    fi
  done
}

fail=0
report() { printf '%s:%s: %s\n' "$1" "$2" "$3"; fail=1; }

check_file() {
  local f="$1" as="${CHECK_DOC_AS:-$1}" dir draftdir cfgdir max line col n=0 fence_re="" in_fm=0 rest target masked
  # A line with more backticks after the opening ones is inline code, not a fence.
  local open_re='^(([[:space:]>]|([-*+]|[0-9]{1,9}[.)])[[:space:]])*)(~{3,}|(`{3,})[^`]*$)' quote quote_re markers seg item item_end_re indent run
  [ -f "$f" ] || { echo "check-doc: no such file: $f" >&2; fail=1; return; }
  # A target folder that does not exist yet (a draft for a new skill) still names where the
  # .editorconfig lookup starts.
  cfgdir="$(dirname "$as")"
  case "$cfgdir" in /*) ;; *) cfgdir="$PWD/$cfgdir" ;; esac
  draftdir="$(cd "$(dirname "$f")" && pwd -P)"
  dir="$(cd "$cfgdir" 2>/dev/null && pwd -P)" || dir="$draftdir"
  [ "${CHECK_DOC_DRAFT_LINKS:-}" = 1 ] && dir="$draftdir"
  max="$(max_line_length "$cfgdir")"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    if [ "$n" -eq 1 ] && [ "$line" = "---" ]; then in_fm=1; continue; fi
    if [ "$in_fm" -eq 1 ]; then [ "$line" = "---" ] && in_fm=0; continue; fi
    # Fences and list items are measured in columns, with a tab stop every 4.
    col="$line"
    # Skip the subprocess in a fence that only its closing line can end, tabs match there as blanks.
    case "$line" in
      *$'\t'*) [ -n "$fence_re" ] && [ "$quote_re" = "^" ] && [ -z "$item_end_re" ] ||
        col="$(printf '%s\n' "$line" | expand -t 4)" ;;
    esac
    if [ -n "$fence_re" ]; then
      # A fence ends with its quote or list item, and the line that ends it is read as usual.
      if [[ ! "$col" =~ $quote_re ]] || { [ -n "$item_end_re" ] && [[ "$col" =~ $item_end_re ]]; }; then
        fence_re=""
      else
        [[ "$col" =~ $fence_re ]] && fence_re=""
        continue
      fi
    fi
    if [[ "$col" =~ $open_re ]]; then
      quote="${BASH_REMATCH[1]//[^>]/}"
      # A list marker before a `>` means the following lines need that much indentation too.
      markers="${BASH_REMATCH[1]}" quote_re="^"
      while [[ "$markers" == *'>'* ]]; do
        seg="${markers%%>*}" markers="${markers#*>}"
        case "$seg" in
          *[![:space:]]*)
            # A line's `>` takes one blank with it, so count that blank even if the opener has none.
            [ "$quote_re" = "^" ] || seg=" ${seg# }"
            quote_re+=" {${#seg},}>" ;;
          *) quote_re+="[[:space:]]*>" ;;
        esac
      done
      run="${BASH_REMATCH[5]:-${BASH_REMATCH[4]}}"
      item="${BASH_REMATCH[1]##*>}" item_end_re="" indent="[[:space:]]*"
      # In a quote, a fence line 4 or more columns past its opener is code.
      if [ -n "$quote" ]; then item="${item# }"; indent=" ? {0,$((${#item} + 3))}"; fi
      # Anything but blanks before the fence is a list marker: less indentation leaves its item,
      # and a closing line 4 or more columns past the item's text is code.
      case "$item" in
        *[![:space:]]*)
          item_end_re="${quote_re}${quote:+ ?} {0,$((${#item} - 1))}[^[:space:]]"
          [ -n "$quote" ] || indent=" {0,$((${#item} + 3))}" ;;
      esac
      fence_re="${quote_re}${indent}[${run:0:1}]{${#run},}[[:space:]]*\$"
      continue
    fi

    mask_spans "$line"
    rest="$masked"
    while [[ "$rest" =~ \]\(([^\)[:space:]]+)\) ]]; do
      target="${BASH_REMATCH[1]}"
      rest="${rest#*"${BASH_REMATCH[0]}"}"
      case "$target" in *://*|mailto:*|\#*) continue ;; esac
      target="${target%%#*}"
      [ -e "$dir/$target" ] || [ -e "$draftdir/$target" ] || report "$f" "$n" "dangling link: $target"
    done

    [ -n "$max" ] && [ "${#line}" -gt "$max" ] || continue
    case "$line" in
      *://*|*']('*) continue ;;
    esac
    [[ "$line" =~ ^[[:space:]]*\| ]] && continue
    [ "${masked:$max:1}" = $'\x01' ] && continue
    report "$f" "$n" "line is ${#line} characters, max $max"
  done < "$f"
}

for f in "$@"; do check_file "$f"; done
exit "$fail"
