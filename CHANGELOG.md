# Changelog

Versions follow `<upstream version>-claude.<port revision>`.

## [0.23.1-claude.13] - 2026-12-19

### Fixed

- `hve-turn-guard` holds the next squad stage while a returned stage or wave has no
  handoff (at most twice; re-dispatching a returned stage and the cold Scribe path
  stay allowed). `Write-SquadHandoff.ps1` credits only deliverables written after
  the previous handoff, so in the `design` and `compliance` live runs a handoff
  written after the next dispatch, or one per parallel unit, was refused and the
  turn stayed unproven. The coordinator host notes now ask, in interactive mode, for
  one handoff per wave with `since` at the wave start. Autopilot accepts only one
  record per handoff, so there the hook also holds a second stage while one is still
  running: autopilot stages run one at a time.
- `hve-turn-guard` no longer records a refused handoff as an owed turn, refuses to
  delete the payload of an unproven turn, and says so when a proof file is gone
  instead of pointing at it.
- Coordinator host notes: a handoff record's deliverable must lie under the role's
  Deliverable Root (for implementation, the change record), and `memberName` is
  needed when an agent appears in several roster rows. With `naming: skip` the
  upstream writer cannot record such an agent at all (Member Names are empty), so
  `init` should recommend `aliases` for `security`, `compliance`, `azure`, `product`
  and `full`. `tests/live-profiles.ps1` now initialises with `aliases`.

## [0.23.1-claude.12] - 2026-12-18

### Changed

- PowerShell 7.6 (LTS) or later is now required (was 7.4). 7.4 and 7.5 run on .NET 8
  and .NET 9, both out of support since 2026-11-10. The build raises the `#Requires`
  of every shipped script from upstream's 7.4 to 7.6, so an older `pwsh` stops with
  PowerShell's own message. Bundle manifests (`minimumPowerShell`) and the
  connector-runner templates written into user repositories keep upstream's 7.4.
  Hooks, `squad-ps`, `hve-mcp-host` and the READMEs say 7.6.
- CI installs a pinned, checksum-verified PowerShell 7.6 instead of the runner's.

### Removed

- `SquadClaudeJson.psm1` from 0.23.1-claude.11: with 7.6 as the minimum,
  `Expand-SquadRoster.ps1` and `Set-SquadModelRouting.ps1` run unchanged.

### Note

- This release was briefly published under 0.23.1-claude.11 together with the
  shim below; the new revision lets clients that already updated to that build
  pick up the change.

## [0.23.1-claude.11] - 2026-12-18

### Fixed

- `Expand-SquadRoster.ps1` and `Set-SquadModelRouting.ps1` (and with it
  `New-SquadDispatchPlan.ps1 -ApplyModelRouting`) failed on PowerShell 7.4 because
  upstream calls `ConvertFrom-Json -DateKind`, which only exists from 7.5. The build
  routed both through `SquadClaudeJson.psm1` (System.Text.Json on 7.4).
- Smoke tests: roster expansion and manual model routing.

## [0.23.1-claude.10] - 2026-12-16

### Added

- Cloud descriptors: further clouds are described in `<id>.json` files
  (`~/.claude/hve-squad/clouds/`, `.claude/hve-squad/clouds/` in a project) instead
  of being built in. No cloud is shipped; `clouds/README.md` and a template explain
  the closed schema. A project descriptor may add a cloud but never replace one, and
  its `mcp` section is ignored.
- `hve-connection-gate` treats the programs a descriptor lists like `az`: with a
  binding they run in the binding's own folder and credential, without one the user
  is asked (`HVE_SQUAD_CLI_GATE`). Calls to the new `cloud` MCP server are checked
  against the binding's roles, operations and target.
- MCP server `cloud` (`hve-mcp-host cloud`, `Start-SquadCloudMcp.ps1`): with
  `HVE_SQUAD_CLOUD_BINDING` it starts the server the descriptor describes, with the
  binding's target and credential; without it, a server with no tools.
- `hve-action-gate` hook (PreToolUse on `Bash` and `PowerShell`, every session): asks
  before commands a descriptor marks as impactful and before `terraform destroy`,
  `tofu apply` and `tofu destroy`, which the upstream gate does not cover.
- `Test-SquadClaudeConnection.ps1 -Clouds` lists loaded and skipped descriptors;
  `-CliLogin` also explains a cloud binding.
- Smoke tests for descriptors, both gates and the cloud server.

### Compatibility

- Cloud bindings are upstream `generic-mcp` bindings (`serverId` = cloud id), so
  `connections.json` keeps the upstream schema and stays valid for HVE Squad in
  GitHub Copilot. No upstream file is patched for this.

## [0.23.1-claude.9] - 2026-12-16

### Changed

- Cost now comes from Claude Code's own OpenTelemetry export instead of the
  ledger's Copilot estimates. Host notes keep the ledger and usage scripts
  running as documented (they find no Copilot session logs and fall back to
  estimates, which is not a failure) but tell every agent never to report the
  estimated cost or credits as the run's cost. The coordinator points users
  to `claude_code.cost.usage` by `agent.name`, launch tags in
  `OTEL_RESOURCE_ATTRIBUTES`, or `/cost`. Telemetry stays opt-in: the plugin
  sets no telemetry variables.

### Added

- README section "Kosten und Telemetrie": opt-in setup, per-agent names with
  `OTEL_LOG_TOOL_DETAILS=1`, per-run profile and pack tags, and why tags
  cannot differ per subagent, the attributes every series carries, and a live
  check against VictoriaMetrics (subagent cost under
  `agent.name=hve-squad:rpi-researcher`, sums equal to the CLI's cost).

## [0.23.1-claude.8] - 2026-12-16

### Fixed

- `hve-turn-guard` missed the proof when the handoff and
  `Test-SquadTurnCompletion.ps1` ran in one chained command, and blocked
  finishing for no reason. It now handles both parts of such a command and
  counts a turn as proven only when the proof reports `"verified": true`.

### Added

- Smoke tests for a chained handoff and proof, and for a failed proof.
- README lists a `product` live run with the turn guard.

## [0.23.1-claude.7] - 2026-12-16

### Added

- `hve-turn-guard` hook (PreToolUse and PostToolUse on `Bash`, `Stop`,
  `SubagentStop`). It denies `Write-SquadHandoff.ps1` without `-PayloadPath`,
  names the `Test-SquadTurnCompletion.ps1` command that each handoff owes, and
  blocks finishing (at most twice) while a turn is unproven.
- Smoke tests for the turn guard. The proof command it names carries the
  repository root, taken from the hook's working folder.

### Changed

- Coordinator host notes require payload-file handoffs and the completion
  proof right after each handoff.
- README lists the security assessment live run and a default-profile run
  in which every turn was proven.

### Fixed

- The coordinator could skip the completion proof by writing handoffs with
  the inline `-Agent`/`-Request` parameters, which leave no proof file.

## [0.23.1-claude.6] - 2026-12-16

### Changed

- Host notes tell agents that upstream instructions for `.vscode/mcp.json`
  (for example `skills/squad/mcp.template.json`) describe the Copilot host,
  and how a binding is activated in Claude Code instead.
- Plugin README lists the `hve-connection-gate` hook and the `ado` MCP server
  under "Enthalten"; plugin and marketplace descriptions mention connection
  bindings; `SECURITY.md` covers the connection gate.

### Added

- Smoke test checks that the hand-written READMEs match the build: agent and
  skill counts, the port's own hooks, and the bundled MCP servers.

## [0.23.1-claude.5] - 2026-12-15

### Added

- Connection-bound Azure DevOps MCP server in the plugin (`.mcp.json`, server
  `ado`). `bin/hve-mcp-host` starts it through the upstream isolated host when
  `HVE_SQUAD_ADO_BINDING` names a binding; without one it is a server with no
  tools. Agents call it as `mcp__plugin_hve-squad_ado__*`.
- `hve-connection-gate` hook for subagents of the plugin and installed
  external agents (the main session is not affected):
  - calls to the bound ADO server are checked against the binding (role,
    operation, explicit project) with the upstream invocation validator;
  - other MCP servers, including claude.ai connectors, are turned away except
    Microsoft Learn and servers listed in `HVE_SQUAD_MCP_ALLOW`;
  - Bash commands running `az`, `azd` or `gh` run with the binding's own CLI
    folder (and, for `gh`, its token); without a binding the user is asked
    (`HVE_SQUAD_CLI_GATE=ask|deny|off`).
- `Test-SquadClaudeConnection.ps1 -CliLogin <bindingId>` shows the binding's
  CLI folder and how to sign in there.
- Smoke test covers the ADO server stub, the gate and the login helper.

### Fixed

- The upstream isolated host left the binding's credential in place but did
  not hand it to `@azure-devops/mcp`, which then signs in interactively as the
  user. The port passes it as `PERSONAL_ACCESS_TOKEN` (`--authentication pat`,
  or `envvar` with `HVE_SQUAD_ADO_AUTH=bearer`).
- Upstream starts the newest `@azure-devops/mcp`, whose tool names (2.10 and
  later) no longer match the agents' tools. The port pins 2.8.1.

## [0.23.1-claude.4] - 2026-12-15

### Added

- Packs: all thirteen packs can be added to a squad. Their roles ship with the
  plugin; their resources are installed on request.
- Pack skills install with APM for Claude Code: the roster catalogs and
  `Install-SquadPackResources.ps1` use `apm install ... --target claude`, which
  writes to `.claude/skills/`.
- `Install-SquadClaudeAgent.ps1` (run through `squad-ps`): installs one of the
  ten externally maintained agents from `github/awesome-copilot`, pinned by
  commit, into `.claude/agents/`. It accepts only sources registered in a
  roster catalog, needs `-Confirmed`, and converts the Copilot frontmatter
  (name, model, tools) for Claude Code. This makes the AWS architect and
  diagnose roles of the `aws` pack available.
- Skill discovery also looks in `.claude/skills` and `~/.claude/skills`
  (`CLAUDE_CONFIG_DIR` respected), so installed pack skills count as present.
- Smoke test covers the agent installer, pack initialization and installed
  pack skills.

### Changed

- Coordinator host notes describe packs, APM, the agent installer and when a
  restart is needed.

### Known limitations

- `microsoft/azure-skills/skills/azure-kubernetes` (pack `aks`) fails to
  install because APM refuses a skill declared together with its
  subdirectory skills. This happens with `--target copilot` as well.

## [0.23.1-claude.3] - 2026-12-15

### Added

- `hve-rules-gate` hook: applies the 42 HVE Core rules by path, as Copilot
  does. Reading a matching file adds a note naming the rules; changing it is
  turned away until the agent has read them (at most three times per rule and
  agent context). State is kept per agent and reset after `/clear` and
  compaction. The build turns the `applyTo` globs into `hooks/hve-rules.tsv`.
- Smoke test covers the rules gate.

### Fixed

- Invoking `/hve-squad:squad` from the main session gave the model none of the
  Claude Code host notes, so it ran `pwsh -File` instead of `squad-ps` and had
  no agent-type mapping. The squad skill now ends with a short host section
  that sends the main session to the coordinator charter.

### Changed

- Host notes and the `hve-rules` skill describe the hook instead of asking
  agents to check the rule table themselves.

## [0.23.1-claude.2] - 2026-12-15

### Added

- All eleven profiles: `full`, `security`, `design`, `accessibility`,
  `architecture`, `azure`, `modernization`, `compliance`, `operations` and
  `product` join `default`.
- All 89 agents and 105 skills of the upstream Copilot plugin, plus the
  `hve-rules` skill that collects the 42 HVE Core rules Copilot applies by path.
- Tool mapping for `ask_user` and for MCP tools (`github`, `ado`,
  `microsoft-docs`); preloaded skills (`skills:`) kept.
- Path rewriting from HVE Core source paths to the plugin layout.
- Plugin icon.
- Smoke test covers every profile's cast and a full-profile dispatch plan.
- Live runs with the `product` and `security` profiles (see README).

### Fixed

- Host notes no longer lead the coordinator to record `passedModel: auto`,
  which `Write-SquadHandoff` rejects. Consumption records leave `passedModel`
  out; the model is `unknown` with `model_source` `unresolved`.
- Licence declaration: 0.23.1-claude.1 shipped `code-review`
  (MIT AND CC-BY-4.0) but declared plain MIT. The plugin now declares every
  licence its skills carry and lists the non-MIT skills in `PORT-NOTICE.md`.

### Changed

- The port revision lives in `port.json` (`revision`).

## [0.23.1-claude.1] - 2026-12-15

First release.

- Converts microsoft/hve-squad v0.23.1 (commit e42d480) with microsoft/hve-core
  35cda9b into a Claude Code plugin and marketplace, profile `default` only.
- 11 agents, 10 skills, 3 hooks (impactful-action gate, state-write guard,
  session start check), `squad-ps` helper.
- Upstream pinned in `upstream.json`; builds are reproducible byte for byte.
- Not included: other profiles and packs, model routing, cost ceiling,
  federation, connectors, Watch Mode, exact usage data.
