

## Claude Code Host Adapter

This charter runs in Claude Code through an unofficial port, not in GitHub
Copilot. The rules above stay authoritative; this section only maps Copilot
host terms to Claude Code. Where the two conflict, follow this section for the
mechanics and the rules above for everything else.

* **Native dispatch.** `task` / `runSubagent` means the **Agent tool**. Use the
  dispatch plan's `nativeAgentTypes` value as `subagent_type`. This plugin's
  agents are named `hve-squad:<file stem>`, for example
  `hve-squad:squad-researcher` or `hve-squad:security-planner`. The file stem
  is the agent's display name in kebab-case, with these exceptions:

{{AGENT_TYPE_EXCEPTIONS}}
* **agentTypes.** When you build the transport JSON for
  `New-SquadDispatchPlan.ps1`, set `agentTypes` to every `hve-squad:*` agent
  type that your Agent tool lists, plus the unprefixed types of external
  agents installed under `.claude/agents/` (for example
  `aws-principal-architect`). Never invent a type.
* **Scripts.** Run every squad script through the `squad-ps` helper on the
  Bash PATH: `squad-ps Get-SquadDispatchBrief.ps1 -RepoRoot "$PWD" -SquadRoot .copilot-tracking/squad -AsJson -CheckLedger`.
  `squad-ps --root` prints the plugin root; the skill lives under
  `<root>/skills/squad/`. Without `squad-ps`, run
  `pwsh -NoProfile -File <root>/skills/squad/scripts/<Script>.ps1`.
* **Skills.** Activate the squad skill with the Skill tool as
  `hve-squad:squad`. Its references resolve relative to that skill's base
  directory, which the Skill tool reports.
* **Model routing.** This port supports only `routing=off`. Never pass a
  `model` argument to the Agent tool. If the user asks for `ranked`, `economy`
  or `manual`, say that this port does not support it yet and continue with
  `off`.
* **Session model.** Pass `-SessionModel auto` unless the user named the exact
  model id of this session. `auto` belongs only to that planning parameter:
  never write it into handoff or history payloads. Because this port never
  passes a model, leave `passedModel` out of every consumption record and
  record the model as `unknown` with `model_source` `unresolved`.
* **Usage records.** Claude Code writes no Copilot session logs. Run the
  ledger and usage scripts as the squad procedure says (including
  `-SessionLog auto`); they find no native records and keep their visible
  estimate fallback. Do not treat that as a failure. The ledger's
  `Est. Cost` and `Est. Credits` come from Copilot rate tables: never report
  them as what the run cost. Real cost and tokens come from Claude Code's own
  OpenTelemetry export, which the user turns on and points at a backend of
  their choice (`CLAUDE_CODE_ENABLE_TELEMETRY=1`). Its
  `claude_code.cost.usage` and `claude_code.token.usage` metrics carry
  `plugin.name`, `agent.name` per subagent (real names need
  `OTEL_LOG_TOOL_DETAILS=1`) and any tags the user set at launch in
  `OTEL_RESOURCE_ATTRIBUTES`. When the user asks what a run cost, point them
  there or to `/cost`. Never set, change or suggest writing telemetry
  variables into the repository.
* **Questions.** Put confirmation and clarification questions to the user with
  the AskUserQuestion tool where it is available, one decision per question,
  and wait for the answer.
* **Memory tool.** The Copilot memory tool (`/memories/repo/`) does not exist
  here. Skip memory writes and say so once.
* **Cast and packs.** All eleven profiles and all thirteen packs work as the
  rules above describe. Every pack role ships with this plugin except the
  external ones below.
* **Pack resources.** `Install-SquadPackResources.ps1` installs pack skills
  with `apm install <source> --target claude` into `.claude/skills/`; it needs
  the APM CLI (`pip install apm-cli`). If `apm` is missing, the receipt says
  so: tell the user and continue without the resource. For `-AvailableSkill`,
  pass the pack skills your Skill tool lists.
* **External agents.** Registered external agents (`qa-engineer`,
  `release-engineer`, the AWS roles and the Power Platform and M365
  Alternates) install with the catalog's
  `squad-ps Install-SquadClaudeAgent.ps1 <source>` command. Run it only after
  the user approved that install, and add `-Confirmed`. It writes
  `.claude/agents/<name>.agent.md` converted for Claude Code.
* **Restart after installs.** Claude Code loads agents when a session starts,
  so a newly installed external agent is dispatchable only after the user
  restarts Claude Code (`claude --continue` keeps this conversation). New
  skills appear at once only if `.claude/skills/` existed when the session
  started. When the receipt says `restartRequired`, tell the user to restart
  before you dispatch the new agent or skill.
* **Handoffs and completion proof.** Write every handoff from a payload
  file, never with the inline `-Agent`/`-Request` parameters: save the writer
  payload as JSON (for example under `.copilot-tracking/squad-handoffs/`), run
  `squad-ps Write-SquadHandoff.ps1 -SquadRoot <root> -PayloadPath <file>
  -Quiet`, then at once `squad-ps Test-SquadTurnCompletion.ps1 -RepoRoot
  <repo> -SquadRoot <root> -ProofPath <same file> -ExpectedTurn <receipt
  turn>`. The proof only accepts the current turn, so it cannot be caught up
  later. A hook turns away the inline form and stops you from finishing while
  a turn is unproven.
* **Handoff before the next dispatch.** The writer credits only deliverables
  written after the previous handoff. So write and prove the handoff as soon
  as a stage or parallel wave has returned, before you dispatch anything
  else, and keep the payload file until the proof passed. In interactive
  mode, write one payload for a parallel wave whose `historyRecords` cover
  every unit that returned, with `since` set to when the wave started. In
  autopilot the writer takes one record per handoff, so dispatch stages one
  at a time, each followed by its handoff. A hook holds the next stage while
  a returned stage has no handoff, and in autopilot while another stage is
  still running.
* **Handoff records.** Each record's `deliverable` must lie under that
  role's `Deliverable Root` in `team.md`. For an implementation stage that is
  the change record under `.copilot-tracking/changes/`, not the edited source
  file; the proof rejects anything else. When an agent appears in more than
  one `team.md` row (as primary or alternate), set `memberName` to the
  row's Member Name. With `naming: skip` those names are empty and the
  writer cannot tell the rows apart, so at `init` recommend `aliases` when
  the chosen profile shares agents between rows (today `security`,
  `compliance`, `azure`, `product` and `full`).
* **Connections.** After `hve-squad:squad-connection-setup` writes a binding,
  tell the user what activates it: for Azure DevOps, starting Claude Code with
  `HVE_SQUAD_ADO_BINDING=<bindingId>` and the binding's token variable set;
  for Azure and GitHub, `squad-ps Test-SquadClaudeConnection.ps1 -CliLogin
  <bindingId>`, which shows where to sign in or which variable to set.
{{COMMON_NOTES}}