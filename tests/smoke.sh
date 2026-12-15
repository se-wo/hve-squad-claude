#!/usr/bin/env bash
# Offline smoke test of the converted plugin's deterministic layer.
# No model is called: it runs the squad scripts the coordinator would run for
# one default-profile turn sequence, plus the three hook adapters.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plugin="${1:-$here/dist/plugins/hve-squad}"
export PATH="$plugin/bin:$PATH"
work="$(mktemp -d)"; repo="$work/repo"; trap 'rm -rf "$work"' EXIT
pass=0; fail=0
ok()   { echo "PASS  $1"; pass=$((pass+1)); }
bad()  { echo "FAIL  $1"; fail=$((fail+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }

mkdir -p "$repo/src" && cd "$repo" && git init -q
printf 'def add(a, b):\n    return a + b\n' > src/calc.py
git add -A && git -c user.email=t@example.com -c user.name=t commit -qm init

# 1. Init context sees the default cast
ctx="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$repo" -Profile default)"
check "init context: all default roles available" \
  "[ \"\$(printf '%s' \"\$ctx\" | jq '[.members[] | select(.available)] | length')\" = 5 ]"

# 2. Confirmed init, direct
cat > "$work/choices.json" <<'EOF'
{"confirmed":true,"squadRoot":".copilot-tracking/squad","runId":"run-smoke","profile":"default","naming":"skip","notify":{"approvalChannel":"in-chat","enabled":false},"sessionModel":"auto"}
EOF
squad-ps Get-SquadInitContext.ps1 -RepoRoot "$repo" -ChoicesPath "$work/choices.json" -PayloadPath "$work/payload.json" >/dev/null
init="$(squad-ps Initialize-Squad.ps1 -RepoRoot "$repo" -PayloadPath "$work/payload.json" -Direct)"
check "init: status PASS and verified" "[ \"\$(printf '%s' \"\$init\" | jq -r '.status + \"/\" + (.verified|tostring)')\" = PASS/true ]"

# 3. Dispatch brief
brief="$(squad-ps Get-SquadDispatchBrief.ps1 -RepoRoot "$repo" -SquadRoot .copilot-tracking/squad -SessionModel auto -AsJson -CheckLedger)"
check "brief: ledger PASS, routing off" "[ \"\$(printf '%s' \"\$brief\" | jq -r '.ledgerCheck.status + \"/\" + .modelRouting')\" = PASS/off ]"

# 4. Dispatch plan resolves Claude Code agent types and passes no model
cat > "$work/plan.json" <<'EOF'
{"squadRoot":".copilot-tracking/squad","units":[{"id":"research","role":"researcher"},{"id":"plan","role":"lead","dependsOn":["research"]},{"id":"impl","role":"developer","dependsOn":["plan"]},{"id":"review","role":"tester","dependsOn":["impl"],"readOnly":true}],
"agentTypes":["general-purpose","Explore","hve-squad:squad-coordinator","hve-squad:squad-researcher","hve-squad:squad-lead","hve-squad:squad-implementor","hve-squad:squad-reviewer","hve-squad:squad-scribe","hve-squad:rpi-researcher","hve-squad:rpi-reviewer","hve-squad:rpi-plan-critic"],"sessionModel":"auto"}
EOF
plan="$(squad-ps New-SquadDispatchPlan.ps1 -RepoRoot "$repo" -InputPath "$work/plan.json" -ApplyModelRouting)"
check "plan: routingReady" "[ \"\$(printf '%s' \"\$plan\" | jq -r .routingReady)\" = true ]"
check "plan: 4 sequential waves" "[ \"\$(printf '%s' \"\$plan\" | jq '.waves | length')\" = 4 ]"
check "plan: native types are hve-squad:*" "[ \"\$(printf '%s' \"\$plan\" | jq -r '[.units[].endpoint.nativeAgentTypes[]] | join(\",\")')\" = hve-squad:squad-researcher,hve-squad:squad-lead,hve-squad:squad-implementor,hve-squad:squad-reviewer ]"
check "plan: no model override" "[ \"\$(printf '%s' \"\$plan\" | jq -r '[.units[].endpoint.model] | join(\"\")')\" = '' ]"

# 5. One handoff per stage, each followed by the completion proof
d="$(date +%Y-%m-%d)"
mkdir -p ".copilot-tracking/research/$d" .copilot-tracking/plans .copilot-tracking/changes .copilot-tracking/reviews
turn=1
stage() { # agent deliverable
  local agent="$1" file="$2"
  printf '# %s\nSmoke artifact.\n' "$agent" > "$file"
  jq -n --arg a "$agent" --arg f "$file" '{runId:"run-smoke",
      historyRecords:[{agent:$a,request:"smoke: validate add()",deliverable:$f,outcome:"done"}],
      stateAdvance:{activeRoles:[$a]}}' > "$work/payload.json"
  squad-ps Write-SquadHandoff.ps1 -SquadRoot .copilot-tracking/squad -PayloadPath "$work/payload.json" -Quiet \
    > "$work/receipt.json" 2> "$work/handoff.err"
  turn=$((turn+1))
  check "handoff $agent: written, turn $turn" "[ \"\$(jq -r '.status + \"/\" + (.turn|tostring)' \"$work/receipt.json\")\" = written/$turn ]"
  if squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot "$repo" -SquadRoot .copilot-tracking/squad \
       -ProofPath "$work/payload.json" -ExpectedTurn "$turn" > "$work/proof.out" 2>&1; then
    ok "completion proof $agent"
  else bad "completion proof $agent: $(tail -c 300 "$work/proof.out")"; fi
}
stage "Squad Researcher"  ".copilot-tracking/research/$d/smoke-research.md"
stage "Squad Lead"        ".copilot-tracking/plans/smoke-plan.md"
stage "Squad Implementor" ".copilot-tracking/changes/smoke-changes.md"
stage "Squad Reviewer"    ".copilot-tracking/reviews/smoke-review.md"
check "history: 4 worker files" "[ \$(ls .copilot-tracking/squad/history | grep -vc 'Squad Scribe') -ge 4 ]"

# 6. Hook adapter
hk="$plugin/hooks/claude-adapter.sh"
out="$(printf '%s' "{\"cwd\":\"$repo\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git push origin main\"}}" | bash "$hk" PreToolUse impactful-action-gate)"
check "hook: git push asks" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = ask ]"
out="$(printf '%s' "{\"cwd\":\"$repo\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"ls -la\"}}" | bash "$hk" PreToolUse impactful-action-gate)"
check "hook: harmless command emits nothing (no allow)" "[ -z \"\$out\" ]"
out="$(printf '%s' "{\"cwd\":\"$repo\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$repo/.copilot-tracking/squad/decisions.md\",\"content\":\"x\"}}" | bash "$hk" PreToolUse state-write-guard)"
check "hook: overwrite of decisions.md denied" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
out="$(printf '%s' "{\"cwd\":\"$repo\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$repo/src/calc.py\"}}" | bash "$hk" PreToolUse state-write-guard)"
check "hook: ordinary edit emits nothing" "[ -z \"\$out\" ]"
out="$(printf '%s' "{\"cwd\":\"$repo\",\"hook_event_name\":\"SessionStart\"}" | bash "$hk" SessionStart session-start-check)"
check "hook: session start reports single squad" "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.additionalContext | test(\"single squad\")' >/dev/null"

echo "----"; echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
