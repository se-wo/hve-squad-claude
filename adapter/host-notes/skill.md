

## Claude Code Host

This skill runs in Claude Code through an unofficial port of HVE Squad.

* **Who coordinates.** The Squad Coordinator is the agent
  `hve-squad:squad-coordinator`. If you are that agent or another squad agent,
  your charter's Claude Code Host Adapter section applies; ignore this bullet.
  If you are the main session and the user invoked this skill, act as the
  coordinator: read `${CLAUDE_PLUGIN_ROOT}/agents/squad-coordinator.agent.md`,
  including its Claude Code Host Adapter section, and follow it before any
  other step.
* **Scripts.** Run squad scripts through the `squad-ps` helper on the Bash
  PATH, for example `squad-ps Get-SquadDispatchBrief.ps1 -RepoRoot "$PWD"`.
  Do not call `pwsh -File` with a plugin path while `squad-ps` is available.
