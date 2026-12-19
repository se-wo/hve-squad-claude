# Unofficial port

This plugin is an unofficial, automated conversion of HVE Squad 0.23.1
(https://github.com/microsoft/hve-squad) and its pinned HVE Core content
(https://github.com/microsoft/hve-core) for Claude Code. It is not published,
endorsed or supported by Microsoft. Upstream licences and notices are kept in
LICENSE.TXT, NOTICE and third-party/.

## Licences

Content is MIT-licensed (Copyright (c) Microsoft Corporation) unless a skill's
SKILL.md declares otherwise. These skills declare other licences and are copied
**unchanged**; their attribution is in the skill itself and in NOTICE and
third-party/:

| Skill | Licence |
|---|---|
| skills/code-review | MIT AND CC-BY-4.0 |
| skills/c4-architecture | CC-BY-4.0 AND MIT |
| skills/architecture-review | CC-BY-4.0 |
| skills/experiment-design | CC-BY-4.0 |
| skills/functional-planner | CC-BY-4.0 AND CC-BY-SA-4.0 |
| skills/outcome-hypothesis | CC-BY-4.0 |
| skills/requirements-author | CC-BY-4.0 |
| skills/ado-backlog | MIT AND CC-BY-4.0 |
| skills/github-backlog | MIT AND CC-BY-4.0 |
| skills/privacy-by-design | CC-BY-4.0 |
| skills/privacy-standards | CC-BY-4.0 AND CC-BY-SA-3.0 AND MIT |
| skills/rai-standards | CC-BY-4.0 |
| skills/owasp-agentic | CC-BY-SA-4.0 |
| skills/owasp-cicd | CC-BY-SA-4.0 |
| skills/owasp-infrastructure | CC-BY-SA-4.0 |
| skills/owasp-llm | CC-BY-SA-4.0 |
| skills/owasp-mcp | CC-BY-SA-4.0 |
| skills/owasp-top-10 | CC-BY-SA-4.0 |
| skills/secure-by-design | OGL-UK-3.0 AND CC-BY-4.0 |
| skills/vex | Apache-2.0 AND CC-BY-4.0 AND MIT |
| skills/analysis-authoring | CC-BY-4.0 |
| skills/data-catalog | CC-BY-4.0 |
| skills/data-science-engineering-foundation | CC-BY-4.0 |
| skills/dataops | CC-BY-4.0 |
| skills/evaluation-design | CC-BY-4.0 |
| skills/feasibility | CC-BY-4.0 |
| skills/ml-experimentation | CC-BY-4.0 |
| skills/hve-slides | MIT AND CC-BY-4.0 |

## Changes made by the conversion

* Agents: frontmatter rewritten for Claude Code (kebab-case names, model aliases,
  tool names, MCP tool names, preloaded skills) with the original name and model
  kept in squad-name and squad-model; agents moved to agents/<file stem>.agent.md;
  upstream subagent lists turned into a sentence; a "Claude Code Host Adapter"
  section appended.
* Paths: references to HVE Core source paths (.github/skills, .github/agents,
  .github/instructions) rewritten to this plugin's layout in agents and in
  MIT-licensed skills and rules.
* Skills flattened to skills/<name>/. HVE Core rules (Copilot instructions)
  collected in the skills/hve-rules skill; the hooks/hve-rules-gate.sh hook
  added by this port makes agents read the matching rules before they change
  a file.
* SquadCoordinator.psm1, Write-SquadHandoff.ps1 and Resolve-SquadModelRoute.ps1
  read squad-name/squad-model; three hook scripts wrapped by
  hooks/claude-adapter.sh; bin/squad-ps added.
* Connections: .mcp.json starts the Azure DevOps server through the upstream
  isolated host (bin/hve-mcp-host), pinned to @azure-devops/mcp 2.8.1 and given
  the binding's own credential (Invoke-SquadProviderAdapter.ps1 patched);
  agents use it as mcp__plugin_hve-squad_ado__*. The hooks/hve-connection-gate.sh
  hook keeps squad agents on their bindings for MCP calls and az/azd/gh.
* Clouds: no cloud beyond upstream's is built in. Port-format cloud descriptors
  (clouds/README.md) tell hve-connection-gate which CLIs belong to a cloud and how
  to isolate them, tell hooks/hve-action-gate.sh which commands are impactful, and
  tell the cloud MCP server (bin/hve-mcp-host cloud) what to start. Bindings for
  such clouds are ordinary upstream generic-mcp bindings; connections.json keeps the
  upstream schema. hve-action-gate also asks before terraform destroy and OpenTofu
  apply/destroy, which the upstream impactful-action-gate does not cover.
* Turn completion: the hooks/hve-turn-guard.sh hook makes the coordinator
  write each handoff from a payload file and prove it with
  Test-SquadTurnCompletion.ps1 before it finishes (coordinator-runtime.md,
  section 5). It also holds the next stage until the returned stage or wave
  has its handoff (in autopilot, also while another stage still runs), and keeps the payload of an unproven turn from being
  deleted.
* Packs: install commands in the roster catalogs target Claude Code
  (apm install ... --target claude); external agents are fetched, pinned by
  commit, from their source repository and converted for Claude Code by
  skills/squad/scripts/Install-SquadClaudeAgent.ps1 when a user installs them.
  They are not bundled.
* PowerShell: 7.6 (LTS) or later. The scripts' #Requires is raised from
  upstream's 7.4 (7.4 and 7.5 are out of support; upstream uses 7.5-only
  parameters); bundle manifests and connector-runner templates keep
  upstream's values.
* Not included: Copilot-only extensions.

Built from microsoft/hve-squad v0.23.1 (commit e42d4800cffea68d8c8dde365dbe8557fbc15b97)
and microsoft/hve-core commit 35cda9b22393efe80333de26155ae32bba919536.