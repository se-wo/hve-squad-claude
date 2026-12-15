#!/usr/bin/env bash
# Applies the HVE Core rules (Copilot instructions with applyTo globs) in Claude Code.
#
# Copilot adds a rule to the context whenever a file that matches the rule's
# applyTo glob is read or written. Claude Code plugins cannot ship path-scoped
# rules, and hook context is capped at 10,000 characters, while single rules
# reach 44 KB. This hook therefore points the agent to the rule files instead
# of inlining them, and remembers per agent context what it has read:
#
#   PostToolUse Read   on a rule file      -> mark the rule as read
#   PostToolUse Read   on a matching file  -> context note naming unread rules
#   PreToolUse  Write|Edit|MultiEdit|NotebookEdit on a matching file
#                                          -> deny while a matching rule is
#                                             unread, naming the files to read
#   SessionStart clear|compact             -> forget the main context's state
#
# A rule turns changes away at most three times per agent context (enough for
# a batch of parallel writes); after that changes go through, so a hook problem
# can never block work for good.
# Any internal failure produces no output, which leaves Claude Code's normal
# behaviour in place.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 0
index="$here/hve-rules.tsv"
rules_dir="$(cd "$here/../skills/hve-rules/rules" 2>/dev/null && pwd)" || exit 0
[ -f "$index" ] || exit 0
# Git Bash on Windows: give the agent a path its Read tool accepts.
if command -v cygpath >/dev/null 2>&1; then rules_dir="$(cygpath -m "$rules_dir")"; fi
input="$(cat)"

# First string value of a JSON key. The hook input is JSON written by Claude
# Code; keys inside string values appear escaped (\"key\") and never match.
json_str() {
  local raw
  raw="$(printf '%s' "$input" | tr '\n' ' ' |
    grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1)" || true
  [ -n "$raw" ] || return 0
  raw="${raw#*:}"; raw="${raw#"${raw%%[![:space:]]*}"}"; raw="${raw#\"}"; raw="${raw%\"}"
  raw="${raw//\\\\/$'\x01'}"; raw="${raw//\\\"/\"}"; raw="${raw//\\\//\/}"
  printf '%s' "${raw//$'\x01'/\\}"
}

event="$(json_str hook_event_name)"
session="$(json_str session_id | tr -cd 'A-Za-z0-9_-')"
agent="$(json_str agent_id | tr -cd 'A-Za-z0-9_-')"
[ -n "$session" ] || exit 0
state="${TMPDIR:-/tmp}/hve-squad-rules/$session"
mkdir -p "$state" 2>/dev/null || exit 0
ctx="${agent:-main}"

if [ "$event" = "SessionStart" ]; then
  case "$(json_str source)" in
    clear|compact) rm -f "$state/main".* ;;
  esac
  exit 0
fi

path="$(json_str file_path)"
[ -n "$path" ] || path="$(json_str notebook_path)"
[ -n "$path" ] || exit 0
path="${path//\\//}"
root="${CLAUDE_PROJECT_DIR:-$(json_str cwd)}"
root="${root//\\//}"; root="${root%/}"

listed() { [ -f "$state/$ctx.$1" ] && grep -qxF "$2" "$state/$ctx.$1"; }
count()  { if [ -f "$state/$ctx.$1" ]; then grep -cxF "$2" "$state/$ctx.$1"; else echo 0; fi; }
max_denials=3

# Reading a rule file marks it as read. Matching on the suffix keeps this
# independent of how the agent spelled the plugin path.
case "$path" in
  */skills/hve-rules/rules/*.md)
    name="${path##*/}"; name="${name%.md}"
    if [ "$event" = "PostToolUse" ] && grep -q "^$name"$'\t' "$index"; then
      listed read "$name" || printf '%s\n' "$name" >> "$state/$ctx.read"
    fi
    exit 0 ;;
esac

# Globs are relative to the project root, and like Copilot, which applies
# rules to workspace files only, the hook ignores files outside the project.
[ -n "$root" ] || exit 0
rel="${path#"$root"/}"
[ "$rel" != "$path" ] || exit 0

pending=()
while IFS=$'\t' read -r name regex; do
  [ -n "$name" ] && [ -n "$regex" ] || continue
  [[ "$rel" =~ $regex ]] || continue
  listed read "$name" && continue
  pending+=("$name")
done < "$index"
[ "${#pending[@]}" -gt 0 ] || exit 0

json_escape() { local s="${1//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "${s//$'\n'/\\n}"; }

case "$event" in
  PreToolUse)
    deny=()
    for name in "${pending[@]}"; do
      [ "$(count denied "$name")" -lt "$max_denials" ] && deny+=("$name")
    done
    [ "${#deny[@]}" -gt 0 ] || exit 0
    msg="HVE rules apply to $rel and are not in your context yet. Read each file below with the Read tool, follow it, then make the change again:"
    for name in "${deny[@]}"; do
      msg+=$'\n'"- $rules_dir/$name.md"
      printf '%s\n' "$name" >> "$state/$ctx.denied"
    done
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(json_escape "$msg")"
    ;;
  PostToolUse)
    note=()
    for name in "${pending[@]}"; do
      listed noted "$name" || listed denied "$name" || note+=("$name")
    done
    [ "${#note[@]}" -gt 0 ] || exit 0
    msg="HVE rules apply to $rel. Read these files before you change it:"
    for name in "${note[@]}"; do
      msg+=$'\n'"- $rules_dir/$name.md"
      printf '%s\n' "$name" >> "$state/$ctx.noted"
    done
    printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$(json_escape "$msg")"
    ;;
esac
exit 0
