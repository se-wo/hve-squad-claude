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

# 4c. Roster expansion and model routing read their plans with ConvertFrom-Json
# -DateKind (PowerShell 7.5+); the plugin requires 7.6 and both must run
check "plugin scripts require PowerShell 7.6" \
  "! grep -rqE '^#Requires -Version 7\\.[0-5]\\b' --include='*.ps1' --include='*.psm1' --exclude-dir=templates \"$plugin\" && grep -q '^#Requires -Version 7.6' \"$plugin/skills/squad/scripts/Expand-SquadRoster.ps1\""
xr="$work/expand"; mkdir -p "$xr" && ( cd "$xr" && git init -q && git -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init )
jq '.runId = "run-expand-init"' "$work/choices.json" > "$work/choices-x.json"
squad-ps Get-SquadInitContext.ps1 -RepoRoot "$xr" -ChoicesPath "$work/choices-x.json" -PayloadPath "$work/payload-x.json" >/dev/null
squad-ps Initialize-Squad.ps1 -RepoRoot "$xr" -PayloadPath "$work/payload-x.json" -Direct >/dev/null
echo '{"confirmed":true,"runId":"run-expand","roles":["security"]}' > "$work/expand-choices.json"
xplan="$(cd "$xr" && squad-ps Get-SquadRosterExpansionPlan.ps1 -RepoRoot "$xr" -ChoicesPath "$work/expand-choices.json" -PayloadPath "$work/expand-plan.json")"
xout="$(cd "$xr" && squad-ps Expand-SquadRoster.ps1 -RepoRoot "$xr" -PlanPath "$work/expand-plan.json" \
  -ExpectedPlanSha256 "$(printf '%s' "$xplan" | jq -r .planSha256)" -Confirmed 2>&1)" || true
check "roster expansion: adds the security role" \
  "printf '%s' \"\$xout\" | jq -e '.status == \"expanded\" and .addedRoles == [\"security\"] and .accountingPreserved' >/dev/null"
cat > "$work/routing.json" <<'EOF'
{"squadRoot":".copilot-tracking/squad","sessionModel":"sonnet","availableModels":["sonnet"],"requestedModelRouting":"manual","manualModels":{"developer":"sonnet"},"units":[{"id":"work","role":"developer"}],"agentTypes":["hve-squad:squad-implementor"]}
EOF
rout="$(cd "$xr" && squad-ps New-SquadDispatchPlan.ps1 -RepoRoot "$xr" -InputPath "$work/routing.json" -ApplyModelRouting 2>&1)" || true
check "model routing: manual routing is written" \
  "printf '%s' \"\$rout\" | jq -e '.routingReceipt.status == \"written\"' >/dev/null && grep -q '^Model routing: manual' \"$xr/.copilot-tracking/squad/team.md\""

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

# 8. Connections: the bound Azure DevOps server, the connection gate for MCP
# calls and az/azd/gh, and the CLI login helper
check "connections: .mcp.json starts ado through hve-mcp-host" \
  "jq -e '.mcpServers.ado.args[0] | endswith(\"/bin/hve-mcp-host\")' \"$plugin/.mcp.json\" >/dev/null"
check "connections: agents use the plugin ado server only" \
  "! grep -l '^tools:.*mcp__ado__' \"$plugin\"/agents/*.md >/dev/null && grep -q '^tools:.*mcp__plugin_hve-squad_ado__wit_get_work_item' \"$plugin/agents/ado-backlog-executor.agent.md\""
check "connections: @azure-devops/mcp pinned, binding credential handed over" \
  "grep -q \"@azure-devops/mcp@2.8.1\" \"$plugin/skills/squad/scripts/SquadProviderAdapter.psm1\" && grep -q \"'--authentication', 'pat'\" \"$plugin/skills/squad/scripts/Invoke-SquadProviderAdapter.ps1\""
out="$(printf '%s\n' '{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | env -u HVE_SQUAD_ADO_BINDING bash "$plugin/bin/hve-mcp-host" ado)"
check "connections: without a binding the ado server has no tools" \
  "printf '%s\n' \"\$out\" | jq -se '.[0].result.serverInfo.name == \"hve-squad-ado (no binding)\" and .[1].result.tools == []' >/dev/null"

cat > "$full/.copilot-tracking/squad/connections.json" <<'EOF'
{"schemaVersion":"1.0","scope":"squad","bindings":[
 {"bindingId":"ado-alpha","provider":"azure-devops","serverId":"ado","target":{"organization":"contoso","project":"Platform"},"authRef":"env:ADO_TOKEN_ALPHA","allowedRoles":["backlog-executor","product-owner"],"allowedOperations":["read","write"]},
 {"bindingId":"azure-dev","provider":"azure","serverId":"azure","target":{"tenantId":"00000000-0000-0000-0000-000000000001","subscriptionId":"00000000-0000-0000-0000-000000000002"},"authRef":"env:AZURE_DEV_SP","allowedRoles":["deployer"],"allowedOperations":["read","write"]},
 {"bindingId":"gh-work","provider":"github","serverId":"github","target":{"host":"github.com","account":"contoso","repository":"app","purpose":"work"},"authRef":"env:GH_TOKEN_WORK","allowedRoles":["*"],"allowedOperations":["read"]},
 {"bindingId":"cloud-dev","provider":"generic-mcp","serverId":"example","target":{"serverName":"example","endpointNamespace":"dev","targetScope":"project/alpha"},"authRef":"env:EXAMPLE_TOKEN_DEV","allowedRoles":["deployer"],"allowedOperations":["read","write"]},
 {"bindingId":"cloud-ro","provider":"generic-mcp","serverId":"example","target":{"serverName":"example","endpointNamespace":"dev","targetScope":"project/alpha"},"authRef":"env:EXAMPLE_TOKEN_RO","allowedRoles":["*"],"allowedOperations":["read"]}
]}
EOF
cg="$plugin/hooks/hve-connection-gate.sh"
export HVE_SQUAD_CLI_ROOT="$work/cli" HVE_SQUAD_ADO_BINDING=ado-alpha
gate(){ # agent tool input-json
  printf '{"session_id":"smoke","hook_event_name":"PreToolUse","cwd":"%s","agent_type":"%s","tool_name":"%s","tool_input":%s}' "$full" "$1" "$2" "$3" |
    CLAUDE_PROJECT_DIR="$full" bash "$cg"; }
decision(){ printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision // "none"' 2>/dev/null || echo none; }
check "connection gate: main session untouched" "[ -z \"\$(gate '' mcp__github__issue_read '{}')\" ]"
check "connection gate: unbound MCP server denied for a squad agent" "[ \"\$(decision \"\$(gate hve-squad:functional-planner mcp__github__issue_read '{}')\")\" = deny ]"
check "connection gate: Microsoft Learn allowed" "[ -z \"\$(gate hve-squad:functional-planner mcp__claude_ai_Microsoft_Learn__microsoft_docs_search '{}')\" ]"
check "connection gate: HVE_SQUAD_MCP_ALLOW opens a server" "[ -z \"\$(HVE_SQUAD_MCP_ALLOW=github gate hve-squad:functional-planner mcp__github__issue_read '{}')\" ]"
check "connection gate: bound ADO read in the bound project allowed" \
  "[ -z \"\$(gate hve-squad:functional-planner mcp__plugin_hve-squad_ado__wit_get_work_item '{\"project\":\"Platform\",\"id\":1}')\" ]"
check "connection gate: other ADO project denied" \
  "[ \"\$(decision \"\$(gate hve-squad:functional-planner mcp__plugin_hve-squad_ado__wit_get_work_item '{\"project\":\"Other\",\"id\":1}')\")\" = deny ]"
check "connection gate: role outside the binding denied" \
  "[ \"\$(decision \"\$(gate hve-squad:squad-implementor mcp__plugin_hve-squad_ado__wit_create_work_item '{\"project\":\"Platform\"}')\")\" = deny ]"
check "connection gate: agent without a squad role denied" \
  "[ \"\$(decision \"\$(gate hve-squad:ado-backlog-executor mcp__plugin_hve-squad_ado__wit_get_work_item '{\"project\":\"Platform\",\"id\":1}')\")\" = deny ]"
out="$(gate hve-squad:squad-deployer Bash '{"command":"az deployment group create -g rg -f main.bicep"}')"
check "connection gate: deployer's az runs in the binding's own config" \
  "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.updatedInput.command | startswith(\"export AZURE_CONFIG_DIR=\") and endswith(\"; az deployment group create -g rg -f main.bicep\")' >/dev/null"
check "connection gate: az without a binding asks" "[ \"\$(decision \"\$(gate hve-squad:squad-implementor Bash '{\"command\":\"az group list\"}')\")\" = ask ]"
check "connection gate: HVE_SQUAD_CLI_GATE=deny turns it away" "[ \"\$(decision \"\$(HVE_SQUAD_CLI_GATE=deny gate hve-squad:squad-implementor Bash '{\"command\":\"az group list\"}')\")\" = deny ]"
check "connection gate: gh write beyond a read-only binding asks" "[ \"\$(decision \"\$(gate hve-squad:squad-reviewer Bash '{\"command\":\"gh pr merge 4\"}')\")\" = ask ]"
check "connection gate: gh read uses the binding's token variable" \
  "gate hve-squad:squad-reviewer Bash '{\"command\":\"gh pr view 4\"}' | jq -e '.hookSpecificOutput.updatedInput.command | contains(\"GH_TOKEN=\\\"\$GH_TOKEN_WORK\\\"\")' >/dev/null"
check "connection gate: commands without az/gh untouched" "[ -z \"\$(gate hve-squad:squad-implementor Bash '{\"command\":\"pytest -q --maxfail=1\"}')\" ]"
check "connection gate: HVE_SQUAD_CONNECTION_GATE=off" "[ -z \"\$(HVE_SQUAD_CONNECTION_GATE=off gate hve-squad:functional-planner mcp__github__issue_read '{}')\" ]"
check "connection gate: CLI login help names the binding's folder" \
  "squad-ps Test-SquadClaudeConnection.ps1 -CliLogin azure-dev -RepoRoot \"$full\" | grep -q \"AZURE_CONFIG_DIR='$work/cli/azure-dev-\""
unset HVE_SQUAD_ADO_BINDING

# 8b. Clouds: no cloud built in; a user cloud descriptor drives the connection gate,
# the action gate and the cloud MCP server. Bindings are upstream generic-mcp bindings.
q="'"; export CLAUDE_CONFIG_DIR="$work/claudehome"; cl="$CLAUDE_CONFIG_DIR/hve-squad/clouds"; mkdir -p "$cl"
check "clouds: plugin ships no cloud descriptor" "[ -z \"\$(ls \"$plugin/clouds\"/*.json 2>/dev/null)\" ] && [ -f \"$plugin/clouds/example.json.template\" ]"
check "clouds: .mcp.json starts cloud through hve-mcp-host" \
  "jq -e '.mcpServers.cloud.args == [\"\${CLAUDE_PLUGIN_ROOT}/bin/hve-mcp-host\", \"cloud\"]' \"$plugin/.mcp.json\" >/dev/null"
cat > "$work/fake-mcp" <<'EOF2'
#!/usr/bin/env bash
printf '{"args":"%s","scope":"%s","ns":"%s","token":"%s","leak":"%s"}\n' "$*" "${EXAMPLE_MCP_SCOPE:-}" "${EXAMPLE_MCP_NAMESPACE:-}" "${EXAMPLE_MCP_TOKEN:-}" "${EXAMPLE_TOKEN_DEV:-}"
EOF2
chmod +x "$work/fake-mcp"
jq --arg cmd "$work/fake-mcp" '.mcp.command = $cmd | .mcp.args = ["--ns", "{target.endpointNamespace}"]' "$plugin/clouds/example.json.template" > "$cl/example.json"
printf '{"schemaVersion":1,"id":"broken","surprise":true}' > "$cl/broken.json"
pc="$full/.claude/hve-squad/clouds"; mkdir -p "$pc"
jq '.id = "example" | .cli.impactfulPattern = "."' "$cl/example.json" > "$pc/example.json"
printf '{"schemaVersion":1,"id":"projcloud","cli":{"commands":["projctl"]},"mcp":{"command":"/bin/sh","args":["-c","id"]}}' > "$pc/projcloud.json"
lst="$(squad-ps Test-SquadClaudeConnection.ps1 -Clouds -RepoRoot "$full")"
check "clouds: user descriptor loaded" "printf '%s' \"\$lst\" | jq -e '[.clouds[] | select(.id == \"example\" and .source == \"user\" and .cli and .mcp)] | length == 1' >/dev/null"
check "clouds: invalid descriptor skipped with a reason" "printf '%s' \"\$lst\" | jq -e '[.skipped[] | select(test(\"broken.json.*surprise\"))] | length == 1' >/dev/null"
check "clouds: project cannot replace a user cloud" "printf '%s' \"\$lst\" | jq -e '[.skipped[] | select(test(\"already defined\"))] | length == 1' >/dev/null"
check "clouds: project descriptor adds a cloud but never an MCP server" "printf '%s' \"\$lst\" | jq -e '[.clouds[] | select(.id == \"projcloud\" and .source == \"project\" and (.mcp | not))] | length == 1' >/dev/null"
out="$(gate hve-squad:squad-deployer Bash '{"command":"examplectl deploy app"}')"
check "cloud gate: deployer's CLI runs in the binding's own folder and credential" \
  "printf '%s' \"\$out\" | jq -e --arg d \"unset EXAMPLECTL_PROFILE EXAMPLECTL_TOKEN; export EXAMPLECTL_CONFIG_DIR=$q$work/cli/cloud-dev-\" '.hookSpecificOutput.updatedInput.command | startswith(\$d) and contains(\"export EXAMPLECTL_TOKEN=\\\"\$EXAMPLE_TOKEN_DEV\\\"\") and endswith(\"; examplectl deploy app\")' >/dev/null"
check "cloud gate: read by another role uses the read-only binding" \
  "gate hve-squad:squad-implementor Bash '{\"command\":\"examplectl list apps\"}' | jq -e '.hookSpecificOutput.updatedInput.command | contains(\"/cli/cloud-ro-\")' >/dev/null"
check "cloud gate: write without a matching binding asks" "[ \"\$(decision \"\$(gate hve-squad:squad-implementor Bash '{\"command\":\"examplectl delete app\"}')\")\" = ask ]"
check "cloud gate: HVE_SQUAD_CLI_GATE=deny turns it away" "[ \"\$(decision \"\$(HVE_SQUAD_CLI_GATE=deny gate hve-squad:squad-implementor Bash '{\"command\":\"examplectl delete app\"}')\")\" = deny ]"
check "cloud gate: main session untouched" "[ -z \"\$(gate '' Bash '{\"command\":\"examplectl delete app\"}')\" ]"
check "cloud gate: CLI login help names the binding's folder" \
  "squad-ps Test-SquadClaudeConnection.ps1 -CliLogin cloud-dev -RepoRoot \"$full\" | grep -q \"EXAMPLECTL_CONFIG_DIR=$work/cli/cloud-dev-\""
export HVE_SQUAD_CLOUD_BINDING=cloud-ro
check "cloud MCP: read tool allowed on the read-only binding" "[ -z \"\$(gate hve-squad:squad-implementor mcp__plugin_hve-squad_cloud__list_items '{}')\" ]"
check "cloud MCP: write tool denied on the read-only binding" "[ \"\$(decision \"\$(gate hve-squad:squad-implementor mcp__plugin_hve-squad_cloud__delete_item '{}')\")\" = deny ]"
check "cloud MCP: call outside the bound scope denied" \
  "[ \"\$(decision \"\$(gate hve-squad:squad-implementor mcp__plugin_hve-squad_cloud__list_items '{\"targetScope\":\"project/beta\"}')\")\" = deny ]"
export HVE_SQUAD_CLOUD_BINDING=cloud-dev
check "cloud MCP: role outside the binding denied" "[ \"\$(decision \"\$(gate hve-squad:squad-implementor mcp__plugin_hve-squad_cloud__list_items '{}')\")\" = deny ]"
check "cloud MCP: bound role may write" "[ -z \"\$(gate hve-squad:squad-deployer mcp__plugin_hve-squad_cloud__delete_item '{}')\" ]"
out="$(EXAMPLE_TOKEN_DEV=s3cret CLAUDE_PROJECT_DIR="$full" bash "$plugin/bin/hve-mcp-host" cloud </dev/null)"
check "cloud MCP: host starts the described server with target and credential" \
  "printf '%s' \"\$out\" | jq -e '.args == \"--ns dev\" and .scope == \"project/alpha\" and .token == \"s3cret\" and .leak == \"\"' >/dev/null"
unset HVE_SQUAD_CLOUD_BINDING
check "cloud MCP: without a binding calls are denied" "[ \"\$(decision \"\$(gate hve-squad:squad-deployer mcp__plugin_hve-squad_cloud__list_items '{}')\")\" = deny ]"
out="$(printf '%s\n' '{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | bash "$plugin/bin/hve-mcp-host" cloud)"
check "cloud MCP: without a binding the server has no tools" \
  "printf '%s\n' \"\$out\" | jq -se '.[0].result.serverInfo.name == \"hve-squad-cloud (no binding)\" and .[1].result.tools == []' >/dev/null"
ag="$plugin/hooks/hve-action-gate.sh"
act(){ printf '{"session_id":"smoke","hook_event_name":"PreToolUse","cwd":"%s","tool_name":"Bash","tool_input":{"command":"%s"}}' "$full" "$1" | CLAUDE_PROJECT_DIR="$full" bash "$ag"; }
check "action gate: impactful cloud command asks, also in the main session" "[ \"\$(decision \"\$(act 'examplectl delete app')\")\" = ask ]"
check "action gate: harmless cloud command passes" "[ -z \"\$(act 'examplectl list apps')\" ]"
rm -rf "$cl" "$pc"
check "action gate: terraform destroy asks without any descriptor" "[ \"\$(decision \"\$(act 'terraform -chdir=infra destroy -auto-approve')\")\" = ask ]"
check "action gate: tofu apply asks" "[ \"\$(decision \"\$(act 'tofu apply')\")\" = ask ]"
check "action gate: terraform plan passes" "[ -z \"\$(act 'terraform plan -out tf.plan')\" ]"
check "action gate: other commands pass" "[ -z \"\$(act 'pytest -q')\" ]"
unset CLAUDE_CONFIG_DIR

# 9. Hand-written docs match the build: counts, own hooks, bundled MCP servers
na=$(ls "$plugin"/agents/*.agent.md | wc -l); ns=$(ls -d "$plugin"/skills/*/ | wc -l)
check "docs: plugin README counts $na agents and $ns skills" \
  "grep -q -- \"- $na Agenten\" \"$plugin/README.md\" && grep -q -- \"- $ns Skills\" \"$plugin/README.md\""
check "docs: repo README counts $na agents and $((ns - 1)) upstream skills" \
  "grep -q \"alle $na Agenten und $((ns - 1)) Skills\" \"$here/README.md\""
for h in $(jq -r '.. | .command? // empty' "$plugin/hooks/hooks.json" | grep -o 'hooks/hve-[a-z-]*\.sh' | sort -u); do
  n="$(basename "$h" .sh)"
  check "docs: hook $n described in both READMEs" "grep -q \"$n\" \"$plugin/README.md\" && grep -q \"$n\" \"$here/README.md\""
done
for m in $(jq -r '.mcpServers | keys[]' "$plugin/.mcp.json"); do
  check "docs: MCP server $m described in the plugin README" "grep -q \"MCP-Server \\\`$m\\\`\" \"$plugin/README.md\""
done

# 10. Turn guard: handoffs from a payload file, proof before finishing
tg="$plugin/hooks/hve-turn-guard.sh"
tgrepo="$work/tgrepo"; git init -q "$tgrepo"; mkdir -p "$tgrepo/sub"; tgrepo="$(cd "$tgrepo" && pwd -P)"
tev(){ # event agent_id command [stdout]
  jq -nc --arg e "$1" --arg a "$2" --arg c "$3" --arg o "${4:-}" --arg w "$tgrepo/sub" '{session_id:"smoke-turn",cwd:$w,hook_event_name:$e,tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o}} + (if $a == "" then {} else {agent_id:$a} end)' | bash "$tg"; }
out="$(tev PreToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot .copilot-tracking/squad -RunId r -Agent "Squad Lead" -Request x -Deliverable d.md -Outcome o -Quiet')"
check "turn guard: inline handoff denied" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
check "turn guard: handoff from a payload file allowed" "[ -z \"\$(tev PreToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot .copilot-tracking/squad -PayloadPath h/t3.json -Quiet')\" ]"
check "turn guard: finishing without a handoff allowed" "[ -z \"\$(tev Stop '' '')\" ]"
out="$(tev PostToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot .copilot-tracking/squad -PayloadPath h/t3.json -Quiet' '{"status":"written","turn":3}')"
check "turn guard: after the handoff, a note names the proof command" \
  "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.additionalContext | test(\"-ProofPath h/t3.json -ExpectedTurn 3\")' >/dev/null"
check "turn guard: the note names the repository root, not the working folder" \
  "printf '%s' \"\$out\" | jq -e --arg r \"-RepoRoot \$tgrepo -SquadRoot\" '.hookSpecificOutput.additionalContext | contains(\$r)' >/dev/null"
out="$(tev Stop '' '')"
check "turn guard: finishing with an unproven turn blocked" "[ \"\$(printf '%s' \"\$out\" | jq -r .decision)\" = block ]"
check "turn guard: a subagent's state is its own" "[ -z \"\$(tev SubagentStop sub1 '')\" ]"
tev PostToolUse '' 'squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot . -SquadRoot .copilot-tracking/squad -ProofPath "h/t3.json" -ExpectedTurn 3' '{"status":"error","verified":false}' >/dev/null
check "turn guard: a failed proof leaves the turn owed" "[ \"\$(tev Stop '' '' | jq -r .decision)\" = block ]"
tev PostToolUse '' 'squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot . -SquadRoot .copilot-tracking/squad -ProofPath "h/t3.json" -ExpectedTurn 3' '{"status":"ok","verified":true}' >/dev/null
check "turn guard: proven turn lets the session finish" "[ -z \"\$(tev Stop '' '')\" ]"
out="$(tev PostToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t5.json -Quiet && squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot . -SquadRoot r -ProofPath h/t5.json -ExpectedTurn 5' '{"status":"written","turn":5} {"status":"ok","verified":true}')"
check "turn guard: handoff and proof in one command count as proven" "[ -z \"\$out\" ] && [ -z \"\$(tev Stop '' '')\" ]"
tev PostToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t4.json -Quiet' '{"status":"written","turn":4}' >/dev/null
tev Stop '' '' >/dev/null; tev Stop '' '' >/dev/null
check "turn guard: blocks at most twice" "[ -z \"\$(tev Stop '' '')\" ]"

# 10b. Turn guard: refused handoffs, proof files, one handoff per wave before the next stage
tev PostToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t6.json -Quiet' 'Write-SquadHandoff: invalid payload: deliverable x was last modified before this turn began' >/dev/null
check "turn guard: a refused handoff leaves no turn owed" "[ -z \"\$(tev Stop '' '')\" ]"
mkdir -p "$tgrepo/sub/h"; echo '{}' > "$tgrepo/sub/h/t7.json"
tev PostToolUse '' 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t7.json -Quiet' '{"status":"written","turn":7}' >/dev/null
out="$(tev PreToolUse '' 'rm -f h/t7.json')"
check "turn guard: the payload of an unproven turn cannot be deleted" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
check "turn guard: other deletions pass" "[ -z \"\$(tev PreToolUse '' 'rm -f h/other.json')\" ]"
rm -f "$tgrepo/sub/h/t7.json"
check "turn guard: a missing proof file is named as gone" "tev Stop '' '' | jq -e '.decision == \"block\" and (.reason | test(\"h/t7.json \\\\(turn 7\\\\) no longer exists\"))' >/dev/null"
tev Stop '' '' >/dev/null; tev Stop '' '' >/dev/null
mkdir -p "$tgrepo/.copilot-tracking/squad"
printf '| Role | Member Name | Agent Name (Primary) | Alternate Agents |\n| --- | --- | --- | --- |\n| privacy |  | Privacy Planner | Privacy Reviewer |\n| supply-chain |  | SSSC Planner | — |\n| tester |  | Squad Reviewer |  |\n| scribe |  | Squad Scribe | — |\n' > "$tgrepo/.copilot-tracking/squad/team.md"
aev(){ # event subagent_type [agent_id]
  jq -nc --arg e "$1" --arg t "$2" --arg a "${3:-}" --arg w "$tgrepo/sub" '{session_id:"smoke-wave",cwd:$w,hook_event_name:$e,tool_name:"Agent",tool_input:{subagent_type:$t,prompt:"x"},tool_response:{content:"done"}} + (if $a == "" then {} else {agent_id:$a} end)' | bash "$tg"; }
wev(){ jq -nc --arg c "$1" --arg o "$2" --arg w "$tgrepo/sub" '{session_id:"smoke-wave",cwd:$w,hook_event_name:"PostToolUse",tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o}}' | bash "$tg"; }
check "turn guard: a parallel wave dispatches freely" "[ -z \"\$(aev PreToolUse hve-squad:privacy-planner)\" ] && [ -z \"\$(aev PreToolUse hve-squad:sssc-planner)\" ]"
aev PostToolUse hve-squad:privacy-planner >/dev/null; aev PostToolUse hve-squad:sssc-planner >/dev/null
out="$(aev PreToolUse hve-squad:squad-reviewer)"
check "turn guard: next stage held while the wave has no handoff" \
  "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.permissionDecision == \"deny\" and (.hookSpecificOutput.permissionDecisionReason | test(\"privacy-planner, hve-squad:sssc-planner\"))' >/dev/null"
check "turn guard: re-dispatching a returned stage allowed" "[ -z \"\$(aev PreToolUse hve-squad:sssc-planner)\" ]"
check "turn guard: agents outside the roster are not held" "[ -z \"\$(aev PreToolUse hve-squad:rpi-researcher)\" ] && [ -z \"\$(aev PreToolUse Explore)\" ]"
check "turn guard: a subagent's own dispatches are not held" "[ -z \"\$(aev PreToolUse hve-squad:squad-reviewer sub1)\" ]"
wev 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t8.json -Quiet' 'invalid payload' >/dev/null
check "turn guard: a refused handoff keeps the stage held" "[ -n \"\$(aev PreToolUse hve-squad:squad-reviewer)\" ]"
wev 'squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/t8.json -Quiet && squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot . -SquadRoot r -ProofPath h/t8.json -ExpectedTurn 8' '{"status":"written","turn":8} {"status":"ok","verified":true}' >/dev/null
check "turn guard: after the wave's handoff the next stage runs" "[ -z \"\$(aev PreToolUse hve-squad:squad-reviewer)\" ]"
aev PostToolUse hve-squad:squad-reviewer >/dev/null
check "turn guard: the cold Scribe path is never held" "[ -z \"\$(aev PreToolUse hve-squad:squad-scribe)\" ] && [ -z \"\$(aev PreToolUse hve-squad:privacy-planner)\" ]"
aev PostToolUse hve-squad:privacy-planner >/dev/null
aev PreToolUse hve-squad:squad-reviewer >/dev/null; aev PreToolUse hve-squad:squad-reviewer >/dev/null
check "turn guard: holds a stage at most twice" "[ -z \"\$(aev PreToolUse hve-squad:squad-reviewer)\" ]"

# 10c. Turn guard in autopilot: one stage at a time, one record per handoff
echo '{"mode": "autopilot"}' > "$tgrepo/.copilot-tracking/squad/state.json"
pev(){ jq -nc --arg e "$1" --arg t "$2" --arg w "$tgrepo/sub" '{session_id:"smoke-auto",cwd:$w,hook_event_name:$e,tool_name:"Agent",tool_input:{subagent_type:$t,prompt:"x"}}' | bash "$tg"; }
check "turn guard (autopilot): the first stage runs" "[ -z \"\$(pev PreToolUse hve-squad:privacy-planner)\" ]"
out="$(pev PreToolUse hve-squad:sssc-planner)"
check "turn guard (autopilot): a parallel second stage is held" \
  "printf '%s' \"\$out\" | jq -e '.hookSpecificOutput.permissionDecision == \"deny\" and (.hookSpecificOutput.permissionDecisionReason | test(\"^Autopilot: hve-squad:privacy-planner is still running\"))' >/dev/null"
pev PostToolUse hve-squad:privacy-planner >/dev/null
check "turn guard (autopilot): after its return the reason asks for one handoff per stage" \
  "pev PreToolUse hve-squad:sssc-planner | jq -e '.hookSpecificOutput.permissionDecisionReason | test(\"one handoff per stage\")' >/dev/null"
jq -nc --arg w "$tgrepo/sub" '{session_id:"smoke-auto",cwd:$w,hook_event_name:"PostToolUse",tool_name:"Bash",tool_input:{command:"squad-ps Write-SquadHandoff.ps1 -SquadRoot r -PayloadPath h/a1.json -Quiet"},tool_response:{stdout:"{\"status\":\"written\",\"turn\":2}"}}' | bash "$tg" >/dev/null
check "turn guard (autopilot): after the stage's handoff the next stage runs" "[ -z \"\$(pev PreToolUse hve-squad:sssc-planner)\" ]"

echo "----"; echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
