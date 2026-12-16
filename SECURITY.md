# Security

The plugin ships hooks that stop or ask before impactful actions (`git push`,
deploys, merges, destructive deletes) and protect the squad's append-only state.
It also keeps squad agents on their connection bindings: the bundled Azure
DevOps MCP server runs only with the selected binding's credential, and the
`hve-connection-gate` hook checks MCP calls and `az`, `azd` and `gh` commands
of squad agents against those bindings.

A way to bypass any of this, for example a squad agent reaching Azure DevOps,
Azure or GitHub with the user's own login without being asked, or any other
security problem in this port, should be
reported privately through GitHub's "Report a vulnerability" button on this
repository, not in a public issue.

Problems in upstream content that also affect the official Copilot plugin belong
to Microsoft: see https://github.com/microsoft/hve-squad/blob/main/SECURITY.md.
