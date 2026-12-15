#!/usr/bin/env bash
# Runs an upstream HVE Squad (GitHub Copilot) hook script and translates its
# input and output for Claude Code.
# Usage: claude-adapter.sh <ClaudeHookEvent> <upstream-script-stem>
#
# Output rules:
#  - "allow" is dropped. In Claude Code an explicit allow skips the normal
#    permission prompt; the upstream scripts use it only as "no objection".
#  - "ask"/"deny" are wrapped in hookSpecificOutput for PreToolUse.
#  - {"additionalContext": ...} is wrapped in hookSpecificOutput for SessionStart.
# Any adapter or script failure produces no output, so Claude Code falls back
# to its normal behaviour instead of being silently allowed.
set -uo pipefail
event="${1:?event}"; stem="${2:?script}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/scripts/$stem.sh"
[ -f "$script" ] || exit 0
input="$(cat)"

# Claude Code names its file-creation tool "Write"; the upstream guard expects "create".
if [ "$event" = "PreToolUse" ]; then
  input="$(printf '%s' "$input" | sed -E 's/"tool_name"[[:space:]]*:[[:space:]]*"Write"/"tool_name":"create"/')"
fi

out="$(printf '%s' "$input" | bash "$script" 2>/dev/null | tr -d '\r' | grep -E '^\{' | tail -1)" || exit 0
[ -n "$out" ] || exit 0

case "$event" in
  PreToolUse)
    if printf '%s' "$out" | grep -Eq '"permissionDecision"[[:space:]]*:[[:space:]]*"(ask|deny)"'; then
      printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse",%s}\n' "${out#\{}"
    fi
    ;;
  SessionStart)
    if printf '%s' "$out" | grep -q '"additionalContext"'; then
      printf '{"hookSpecificOutput":{"hookEventName":"SessionStart",%s}\n' "${out#\{}"
    fi
    ;;
esac
exit 0
