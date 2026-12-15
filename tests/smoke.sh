#!/usr/bin/env bash
# Offline smoke test of the converted plugin's deterministic layer.
# No model is called: it runs the squad scripts the coordinator would run for
# one default-profile turn sequence, checks every profile's cast and a full-profile
# dispatch plan, checks the converted agents, and runs the hook adapters and
# the rules gate.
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

# 1b. Every profile: each member resolves to a shipped agent
for p in default full security design accessibility architecture azure modernization compliance operations product; do
  c="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$repo" -Profile "$p")"
  check "profile $p: all members available" \
    "printf '%s' \"\$c\" | jq -e '(.members | length) > 0 and ([.members[] | select(.available | not)] | length) == 0' >/dev/null"
done

# 1c. Converted agents: name equals file stem, preloaded skills are shipped
names_ok=1; skills_ok=1
for f in "$plugin"/agents/*.agent.md; do
  stem="$(basename "$f" .agent.md)"
  front="$(awk 'NR==1{next} /^---$/{exit} {print}' "$f")"
  [ "$(printf '%s\n' "$front" | sed -n 's/^name: //p')" = "$stem" ] || { names_ok=0; echo "  name mismatch: $stem"; }
  for s in $(printf '%s\n' "$front" | awk '/^skills:/{k=1;next} k&&/^  - /{print $2;next} {k=0}'); do
    [ -f "$plugin/skills/$s/SKILL.md" ] || { skills_ok=0; echo "  $stem preloads missing skill $s"; }
  done
done
check "agents: name equals file stem ($(ls "$plugin"/agents | wc -l) agents)" "[ $names_ok = 1 ]"
check "agents: every preloaded skill is shipped" "[ $skills_ok = 1 ]"
check "skills: squad skill carries the Claude Code host section" "grep -q '^## Claude Code Host$' \"$plugin/skills/squad/SKILL.md\""
check "skills: hve-rules lists every rule file" \
  "[ \$(ls \"$plugin/skills/hve-rules/rules\" | wc -l) = \$(grep -c '^| \[' \"$plugin/skills/hve-rules/SKILL.md\") ]"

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

# 4b. Full profile: every role resolves to a Claude Code agent type, no model;
# the three live-Azure roles wait for a connection binding, as upstream requires
full="$work/full"; mkdir -p "$full" && ( cd "$full" && git init -q && git -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init )
jq '.profile = "full" | .runId = "run-full"' "$work/choices.json" > "$work/choices-full.json"
squad-ps Get-SquadInitContext.ps1 -RepoRoot "$full" -ChoicesPath "$work/choices-full.json" -PayloadPath "$work/payload-full.json" >/dev/null
squad-ps Initialize-Squad.ps1 -RepoRoot "$full" -PayloadPath "$work/payload-full.json" -Direct >/dev/null
types="$(ls "$plugin/agents" | sed 's/\.agent\.md$//; s/^/hve-squad:/' | jq -R . | jq -sc .)"
roles="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$full" -Profile full | jq -c '[.members[].role[0]]')"
jq -n --argjson r "$roles" --argjson t "$types" '{squadRoot:".copilot-tracking/squad",sessionModel:"auto",agentTypes:$t,
  units:[$r[] | select(IN("deployer","asbuilt-author","azure-diagnose") | not) | {id:.,role:.,readOnly:true}]}' > "$work/plan-full.json"
fplan="$(cd "$full" && squad-ps New-SquadDispatchPlan.ps1 -RepoRoot "$full" -InputPath "$work/plan-full.json" -ApplyModelRouting)"
check "full plan: dispatchReady with $(printf '%s' "$roles" | jq 'length - 3') roles" "[ \"\$(printf '%s' \"\$fplan\" | jq -r .dispatchReady)\" = true ]"
check "full plan: every unit has an hve-squad:* type" \
  "printf '%s' \"\$fplan\" | jq -e 'all(.units[]; [.endpoint.nativeAgentTypes[]] | length > 0 and all(startswith(\"hve-squad:\")))' >/dev/null"
check "full plan: no model override" "[ \"\$(printf '%s' \"\$fplan\" | jq -r '[.units[].endpoint.model // \"\" | select(. != \"\")] | length')\" = 0 ]"
jq '.units = [{id:"deploy",role:"deployer"}]' "$work/plan-full.json" > "$work/plan-azure.json"
aplan="$(cd "$full" && squad-ps New-SquadDispatchPlan.ps1 -RepoRoot "$full" -InputPath "$work/plan-azure.json" -ApplyModelRouting)"
check "full plan: deployer waits for an Azure connection binding" \
  "printf '%s' \"\$aplan\" | jq -e '.dispatchReady == false and .connectionBlockers[0].reasonCode == \"connection-binding-not-found\"' >/dev/null"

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

# 6b. Rules gate: names the matching rules, turns away the first change, lets
# it through once the rules are read, keeps state per agent context
gate="$plugin/hooks/hve-rules-gate.sh"; rdir="$plugin/skills/hve-rules/rules"
export TMPDIR="$work/tmp"; mkdir -p "$TMPDIR"; unset CLAUDE_PROJECT_DIR
ev(){ printf '{"session_id":"smoke","hook_event_name":"%s","cwd":"%s","agent_id":"%s","tool_name":"%s","tool_input":{"file_path":"%s"}}' "$1" "$repo" "$2" "$3" "$4"; }
check "rules index: one line per rule with a glob" "[ \$(wc -l < \"$plugin/hooks/hve-rules.tsv\") = \$(ls \"$rdir\" | wc -l) ]"
out="$(ev PreToolUse a1 Write "$repo/src/new.py" | bash "$gate")"
check "rules gate: first .py write denied" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
check "rules gate: names python-script, python-tests, uv-projects" \
  "printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecisionReason | grep -c 'rules/\\(python-script\\|python-tests\\|uv-projects\\)\\.md' | grep -qx 3"
out="$(ev PreToolUse a1 Write "$repo/src/other.py" | bash "$gate")"
check "rules gate: parallel write of another .py file also denied" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
ev PreToolUse a1 Write "$repo/src/new.py" | bash "$gate" >/dev/null
out="$(ev PreToolUse a1 Write "$repo/src/new.py" | bash "$gate")"
check "rules gate: after three denials the change goes through" "[ -z \"\$out\" ]"
out="$(ev PreToolUse a2 Edit "$repo/src/calc.py" | bash "$gate")"
check "rules gate: other agent context is denied on its own" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
for r in markdown writing-style; do ev PostToolUse a3 Read "$rdir/$r.md" | bash "$gate" >/dev/null; done
out="$(ev PreToolUse a3 Write "$repo/docs/guide.md" | bash "$gate")"
check "rules gate: rules already read, write goes through" "[ -z \"\$out\" ]"
out="$(ev PostToolUse a4 Read "$repo/infra/main.tf" | bash "$gate")"
check "rules gate: reading a .tf file adds a note naming terraform" \
  "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.additionalContext | test(\"rules/terraform.md\")' >/dev/null"
out="$(ev PreToolUse a5 Write "$repo/data.json" | bash "$gate")"
check "rules gate: file without rules emits nothing" "[ -z \"\$out\" ]"
out="$(ev PreToolUse a5 Write "$work/elsewhere/helper.py" | bash "$gate")"
check "rules gate: file outside the project emits nothing" "[ -z \"\$out\" ]"

# 7. Packs: every pack role resolves except the two AWS roles, which come
# from external agents; the agent installer converts a registered agent for
# Claude Code; installed pack skills count as present
allpacks=power-platform,m365-copilot,aws,foundry,fabric,dotnet,aks,azure-functions,azure-cloud,ai-infra,cloud-native,azure-migrate,sovereign-cloud
pk="$work/packs"; mkdir -p "$pk" && ( cd "$pk" && git init -q )
c="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$pk" -Profile default -Pack "$allpacks")"
check "packs: all thirteen packs resolve" "[ \"\$(printf '%s' \"\$c\" | jq '.packs | length')\" = 13 ]"
check "packs: only aws-architect and aws-diagnose are missing before install" \
  "[ \"\$(printf '%s' \"\$c\" | jq -r '[.members[] | select(.available | not) | .role[0]] | sort | join(\",\")')\" = aws-architect,aws-diagnose ]"
check "packs: every resource installs with --target claude or the agent installer" \
  "printf '%s' \"\$c\" | jq -e 'all(.packResources[]; .installOrEntry | test(\"--target claude$|^squad-ps Install-SquadClaudeAgent\\\\.ps1 \"))' >/dev/null"
check "packs: no copilot target left in the squad skill" "! grep -rq --include='*.md' -- '--target copilot' \"$plugin/skills/squad\""
mkdir -p "$pk/.claude/skills/aks-known-issues" && printf -- '---\nname: aks-known-issues\ndescription: fixture\n---\n' > "$pk/.claude/skills/aks-known-issues/SKILL.md"
c="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$pk" -Profile default -Pack aks)"
check "packs: a skill in .claude/skills counts as installed" \
  "printf '%s' \"\$c\" | jq -e '[.packResources[] | select(.resource == \"aks-known-issues\")][0].installedOnDisk' >/dev/null"

cat > "$work/aws.agent.md" <<'EOF'
---
name: 'AWS Incident Triage'
description: 'Fixture for the agent installer.'
model: 'Claude Sonnet 4.6'
tools: ['codebase', 'edit', 'ask_user', 'github/search_code', 'vscode/openSimpleBrowser']
---

# AWS Incident Triage
EOF
src=github/awesome-copilot/agents/aws-incident-triage.agent.md#dc0083dbe22133bfa7ce3500dee85e187e0cd47a
if squad-ps Install-SquadClaudeAgent.ps1 "$src" -RepoRoot "$pk" -ContentPath "$work/aws.agent.md" > "$work/agent.out" 2>&1; then
  bad "agent installer: refuses without -Confirmed"; else ok "agent installer: refuses without -Confirmed"; fi
if squad-ps Install-SquadClaudeAgent.ps1 "github/awesome-copilot/agents/unknown.agent.md#dc0083dbe22133bfa7ce3500dee85e187e0cd47a" \
     -RepoRoot "$pk" -Confirmed -ContentPath "$work/aws.agent.md" > "$work/agent.out" 2>&1; then
  bad "agent installer: refuses an unregistered source"; else ok "agent installer: refuses an unregistered source"; fi
rc="$(squad-ps Install-SquadClaudeAgent.ps1 "$src" -RepoRoot "$pk" -Confirmed -ContentPath "$work/aws.agent.md")"
af="$pk/.claude/agents/aws-incident-triage.agent.md"
front="$(awk 'NR==1{next} /^---$/{exit} {print}' "$af")"
check "agent installer: receipt asks for a restart" "printf '%s' \"\$rc\" | jq -e '.restartRequired == true and .agentType == \"aws-incident-triage\"' >/dev/null"
check "agent installer: name is the file stem, display name kept" \
  "printf '%s\n' \"\$front\" | grep -qx 'name: aws-incident-triage' && printf '%s\n' \"\$front\" | grep -q '^squad-name: .*AWS Incident Triage'"
check "agent installer: model mapped to sonnet" "printf '%s\n' \"\$front\" | grep -qx 'model: sonnet'"
check "agent installer: tools mapped to Claude Code" \
  "printf '%s' \"\$rc\" | jq -e '(.tools | index(\"Read\") and index(\"Edit\") and index(\"AskUserQuestion\") and index(\"mcp__github__search_code\")) and (.droppedTools == [\"vscode/openSimpleBrowser\"])' >/dev/null"
c="$(squad-ps Get-SquadInitContext.ps1 -RepoRoot "$pk" -Profile default -Pack aws)"
check "agent installer: aws-diagnose available after install" \
  "printf '%s' \"\$c\" | jq -e '[.members[] | select(.role[0] == \"aws-diagnose\")][0].available' >/dev/null"

echo "----"; echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
