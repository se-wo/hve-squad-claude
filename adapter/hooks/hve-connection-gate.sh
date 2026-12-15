#!/usr/bin/env bash
# Keeps squad agents on their connection bindings (PreToolUse, mcp__.* and Bash).
#
# Copilot's squad isolates only its Azure DevOps MCP server; everything else
# runs with the user's own logins. This hook closes that gap in Claude Code for
# subagents of this plugin (agent types hve-squad:*) and for external agents
# installed by Install-SquadClaudeAgent.ps1. The main session is never touched.
#
#   MCP call to the plugin's bound server (mcp__plugin_hve-squad_ado__*)
#       -> checked against the binding by Test-SquadClaudeConnection.ps1
#   MCP call to a server in the allowlist (read-only Microsoft Learn by default,
#   plus HVE_SQUAD_MCP_ALLOW, comma-separated server names; "*" allows all)
#       -> allowed
#   any other MCP call (your own servers, claude.ai connectors)
#       -> turned away
#   Bash command running az, azd or gh
#       -> with a binding for the agent's role: rewritten to use the binding's
#          own CLI configuration; without one: HVE_SQUAD_CLI_GATE decides
#          (ask, the default; deny; off)
#
# HVE_SQUAD_CONNECTION_GATE=off switches the hook off.
set -uo pipefail
[ "${HVE_SQUAD_CONNECTION_GATE:-on}" = off ] && exit 0
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 0
input="$(cat)"

json_str() {
  local raw
  raw="$(printf '%s' "$input" | tr '\n' ' ' |
    grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]|\\\\.)*\"" | head -1)" || true
  [ -n "$raw" ] || return 0
  raw="${raw#*:}"; raw="${raw#"${raw%%[![:space:]]*}"}"; raw="${raw#\"}"; raw="${raw%\"}"
  raw="${raw//\\\\/$'\x01'}"; raw="${raw//\\\"/\"}"; raw="${raw//\\\//\/}"
  printf '%s' "${raw//$'\x01'/\\}"
}
deny() {
  local r="${1//\\/\\\\}"; r="${r//\"/\\\"}"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$r"
  exit 0
}

agent="$(json_str agent_type)"
[ -n "$agent" ] || exit 0
project="${CLAUDE_PROJECT_DIR:-$(json_str cwd)}"
case "$agent" in
  hve-squad:*) ;;
  *) case "$agent" in *[!A-Za-z0-9._-]*) exit 0 ;; esac
     grep -q '^squad-external-source:' "$project/.claude/agents/$agent.agent.md" 2>/dev/null || exit 0 ;;
esac

check() {
  local pwsh
  pwsh="$(command -v pwsh || command -v pwsh-preview || true)"
  [ -n "$pwsh" ] || deny "hve-connection-gate needs PowerShell 7.4+ (pwsh) to check this call."
  printf '%s' "$input" | "$pwsh" -NoProfile -NonInteractive -File "$here/../skills/squad/scripts/Test-SquadClaudeConnection.ps1" ||
    deny "hve-connection-gate could not check this call."
  exit 0
}

tool="$(json_str tool_name)"
case "$tool" in
  mcp__*)
    server="${tool#mcp__}"; server="${server%%__*}"
    [ "$server" = "plugin_hve-squad_ado" ] && check
    allow=",microsoft-docs,Microsoft_Learn,claude_ai_Microsoft_Learn,${HVE_SQUAD_MCP_ALLOW:-},"
    case "$allow" in *",*,"*|*",$server,"*) exit 0 ;; esac
    deny "Squad agents use only connection-bound MCP servers. '$server' is not bound, so this call would act with the user's own access. Report what you needed instead; the user can allow the server with HVE_SQUAD_MCP_ALLOW=$server."
    ;;
  Bash)
    printf '%s' "$(json_str command)" | grep -qE '(^|[^A-Za-z0-9_./-])(az|azd|gh)([[:space:]]|$)' && check
    ;;
esac
exit 0
