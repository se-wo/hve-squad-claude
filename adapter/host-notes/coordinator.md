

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
  type that your Agent tool lists. Never invent a type.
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
* **Usage records.** Claude Code writes no Copilot session logs. Exact native
  usage is therefore unavailable; the ledger keeps its visible estimate
  fallback. Do not treat that as a failure.
* **Questions.** Put confirmation and clarification questions to the user with
  the AskUserQuestion tool where it is available, one decision per question,
  and wait for the answer.
* **Memory tool.** The Copilot memory tool (`/memories/repo/`) does not exist
  here. Skip memory writes and say so once.
* **Shipped cast.** All eleven profiles are available (`default`, `full`,
  `security`, `design`, `accessibility`, `architecture`, `azure`,
  `modernization`, `compliance`, `operations`, `product`), with every role
  they seed. **Packs are not supported** in this port: do not propose a pack;
  if the user asks for one, say so and continue with the profile alone. Roles
  that need an external install (`qa-engineer`, `release-engineer`,
  `aws-architect`, `aws-diagnose`) are not shipped; stop and say so instead of
  improvising, as the rules above require.
{{COMMON_NOTES}}