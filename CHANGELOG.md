# Changelog

Versions follow `<upstream version>-claude.<port revision>`.

## [0.23.1-claude.1] - 2026-12-15

First release.

- Converts microsoft/hve-squad v0.23.1 (commit e42d480) with microsoft/hve-core
  35cda9b into a Claude Code plugin and marketplace, profile `default` only.
- 11 agents, 10 skills, 3 hooks (impactful-action gate, state-write guard,
  session start check), `squad-ps` helper.
- Upstream pinned in `upstream.json`; builds are reproducible byte for byte.
- Not included: other profiles and packs, model routing, cost ceiling,
  federation, connectors, Watch Mode, exact usage data.
