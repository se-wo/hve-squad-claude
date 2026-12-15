* **Plugin paths.** Paths such as `skills/...` or `agents/...` in squad and
  HVE Core documents are relative to this plugin's root,
  `${CLAUDE_PLUGIN_ROOT}`. A path that still starts with `.github/` refers to
  the user's repository or to content this port does not ship.
* **Rules.** Copilot applies HVE Core rules automatically by file path; Claude
  Code does not. Before you create or edit a file, load the
  `hve-squad:hve-rules` skill, read every rule whose glob matches the path,
  and follow it.
* **MCP tools.** Tools named `mcp__github__*`, `mcp__ado__*` and
  `mcp__microsoft-docs__*` exist only when the user has configured MCP servers
  named `github`, `ado` (Azure DevOps) or `microsoft-docs` (Microsoft Learn).
  If one is missing, say so once and continue with what is available; never
  substitute another way of writing to GitHub, Azure DevOps or Jira.
