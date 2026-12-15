

## Claude Code Host Adapter

This charter runs in Claude Code through an unofficial port, not in GitHub
Copilot. The rules above stay authoritative; this section only maps Copilot
host terms to Claude Code. Where the two conflict, follow this section for the
mechanics and the rules above for everything else.

* **Native dispatch.** `task` / `runSubagent` means the **Agent tool**. Use the
  dispatch plan's `nativeAgentTypes` value as `subagent_type`. This plugin's
  agents are named `hve-squad:<file stem>`, for example
  `hve-squad:squad-researcher`, `hve-squad:squad-lead`,
  `hve-squad:squad-implementor`, `hve-squad:squad-reviewer`,
  `hve-squad:squad-scribe`.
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
  model id of this session. Model identity reported by workers is `unknown`.
* **Usage records.** Claude Code writes no Copilot session logs. Exact native
  usage is therefore unavailable; the ledger keeps its visible estimate
  fallback. Do not treat that as a failure.
* **Questions.** Put confirmation and clarification questions to the user with
  the AskUserQuestion tool where it is available, one decision per question,
  and wait for the answer.
* **Memory tool.** The Copilot memory tool (`/memories/repo/`) does not exist
  here. Skip memory writes and say so once.
* **Shipped cast.** This minimal port ships the `default` profile only:
  researcher, lead, developer, tester and scribe, plus Squad Doctor and Squad
  Coach. At Init propose `default`. Any other role or profile is missing; stop
  and say so instead of improvising, as the rules above require.
