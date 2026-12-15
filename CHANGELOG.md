# Changelog

Versions follow `<upstream version>-claude.<port revision>`.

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
