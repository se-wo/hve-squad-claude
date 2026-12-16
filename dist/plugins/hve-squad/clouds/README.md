# Cloud-Beschreibungen

Das Plugin kennt keine Cloud außer denen, die Upstream mitbringt (Azure, Azure DevOps,
GitHub). Jede weitere Cloud beschreibst du mit einer Datei `<id>.json`. Die Gates und
der MCP-Server `cloud` lesen sie, Code muss sich dafür nicht ändern.

## Wo die Dateien liegen

| Ordner | Wirkung |
|---|---|
| `${CLAUDE_CONFIG_DIR:-~/.claude}/hve-squad/clouds/` | deine eigenen Clouds; ersetzt eine gleichnamige Plugin-Datei |
| `<Projekt>/.claude/hve-squad/clouds/` | Clouds eines Repositorys; darf nur ergänzen, nichts ersetzen, und sein Abschnitt `mcp` wird ignoriert |
| `clouds/` im Plugin | leer; das Plugin bringt keine Cloud mit |

Ein Repository kann die Gates also strenger machen, aber nicht bestimmen, welches Programm
das Plugin als MCP-Server startet.

## Aufbau

Vorlage: [`example.json.template`](example.json.template). Das Schema ist geschlossen,
unbekannte Felder machen die Datei ungültig. `id` muss dem Dateinamen entsprechen.

| Feld | Bedeutung |
|---|---|
| `cli.commands` | Programme der Cloud, z.B. die CLI |
| `cli.readPattern` | Regex auf die Argumente; Treffer heißt lesend, sonst schreibend |
| `cli.impactfulPattern` | Regex auf die Argumente; Treffer fragt immer erst nach (alle Sitzungen) |
| `cli.isolation.env` | Variablen, die die CLI auf den Ordner der Bindung lenken |
| `cli.isolation.unset` | Variablen, die vorher entfernt werden (eigene Profile, Tokens) |
| `cli.isolation.credentialEnv` | Variable, in die das Credential der Bindung kommt |
| `mcp.command`, `mcp.args`, `mcp.env` | wie der MCP-Server der Cloud startet |
| `mcp.credentialEnv` | Variable, in die der Server das Credential der Bindung bekommt |
| `mcp.readOnlyToolPattern` | Regex auf Tool-Namen; Treffer heißt lesend, sonst schreibend |
| `impactfulPatterns` | Regex auf den ganzen Befehl, z.B. für eigene Deploy-Werkzeuge |

Platzhalter in `env` und `args`: `{bindingId}`, `{bindingDir}`, `{target.serverName}`,
`{target.endpointNamespace}`, `{target.targetScope}`, `{target.resourceId}`.

## Bindung

Die Bindung ist ein gewöhnlicher Upstream-Eintrag mit `provider: "generic-mcp"` in
`connections.json`. `serverId` und `target.serverName` sind die `id` der Beschreibung.
Die Datei bleibt damit auch für HVE Squad in GitHub Copilot gültig.

```json
{"bindingId":"cloud-dev","provider":"generic-mcp","serverId":"example",
 "target":{"serverName":"example","endpointNamespace":"dev","targetScope":"project/alpha"},
 "authRef":"env:EXAMPLE_TOKEN_DEV","allowedRoles":["deployer","iac-author"],"allowedOperations":["read","write"]}
```

`HVE_SQUAD_CLOUD_BINDING=cloud-dev` startet den MCP-Server `cloud` für diese Bindung.
`squad-ps Test-SquadClaudeConnection.ps1 -Clouds` zeigt, welche Beschreibungen gefunden
und welche übersprungen wurden.
