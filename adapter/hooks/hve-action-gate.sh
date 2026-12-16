#!/usr/bin/env bash
# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#
# Impactful-Action Gate for what the upstream gate does not know (PreToolUse, Bash and
# PowerShell, every session). Asks the user first for:
#   terraform destroy, tofu apply, tofu destroy (cloud-neutral IaC)
#   commands a cloud descriptor marks as impactful (cli.impactfulPattern, impactfulPatterns)
# Cloud descriptors are <id>.json files in <plugin>/clouds/,
# ${CLAUDE_CONFIG_DIR:-~/.claude}/hve-squad/clouds/ and <project>/.claude/hve-squad/clouds/.
# Without descriptors and without terraform/tofu in the command it does nothing and
# starts no PowerShell.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 0
input="$(cat)"
. "$here/hve-clouds.sh"
project="${CLAUDE_PROJECT_DIR:-$(json_str cwd)}"
if ! clouds_present "$project"; then
  printf '%s' "$(json_str command)" | grep -qE '(^|[^A-Za-z0-9_./-])(terraform|tofu)[[:space:]]' || exit 0
fi
pwsh="$(command -v pwsh || command -v pwsh-preview || true)"
if [ -z "$pwsh" ]; then
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"hve-action-gate needs PowerShell 7.4+ (pwsh) to check this command."}}\n'
  exit 0
fi
printf '%s' "$input" | "$pwsh" -NoProfile -NonInteractive -File "$here/../skills/squad/scripts/Test-SquadClaudeAction.ps1"
exit 0
