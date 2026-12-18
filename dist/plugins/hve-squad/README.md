# HVE Squad für Claude Code (inoffizieller Port)

Dieses Plugin bringt den Koordinationsablauf von [HVE Squad](https://github.com/microsoft/hve-squad)
nach Claude Code: Ein Squad Coordinator verteilt eine Anfrage auf Researcher, Lead,
Implementor und Reviewer, hält die Reihenfolge Research → Plan → Implement → Review ein
und schreibt Entscheidungen, History und Verbrauch nach `.copilot-tracking/squad/` ins Repo.

Es ist eine automatische Konvertierung des offiziellen GitHub-Copilot-Plugins und wird
nicht von Microsoft herausgegeben oder unterstützt. Siehe `PORT-NOTICE.md`.

## Voraussetzungen

- Claude Code
- PowerShell 7.6+ (`pwsh`) auf dem PATH

## Installation

Aus dem Marketplace:

```text
/plugin install hve-squad --marketplace se-wo/hve-squad-claude
```

Oder lokal ohne Installation: `claude --plugin-dir <repo>/dist/plugins/hve-squad`.

## Start

```bash
claude --agent hve-squad:squad-coordinator
```

Dann `init` senden, die Fragen beantworten (Profil wählen, z. B. `default` oder `security`), und danach die Arbeitsanfrage,
z. B. `Füge dem Login-Formular Eingabevalidierung hinzu, mit Tests` oder mit
`mode=autopilot` davor.

## Enthalten

- Alle elf Profile: `default`, `full`, `security`, `design`, `accessibility`,
  `architecture`, `azure`, `modernization`, `compliance`, `operations`, `product`
- 89 Agenten (Squad und HVE Core), aufrufbar als `hve-squad:<name>`, z. B.
  `hve-squad:squad-coordinator`, `hve-squad:security-planner`, `hve-squad:prd-builder`
- 106 Skills, darunter `hve-squad:squad`, die RPI-Skills, `code-review` und
  `hve-rules` (die Copilot-Rules von HVE Core)
- Hooks: Freigabe-Haltepunkt vor `git push`, Deploy, Merge usw.; Schutz der
  append-only-Dateien des Squad-States; Statushinweis beim Sitzungsstart;
  `hve-rules-gate`, das vor dem Schreiben einer Datei die passenden Rules lesen lässt;
  `hve-connection-gate`, das Squad-Agenten bei MCP-Aufrufen und bei `az`, `azd` und `gh` an
  ihre Verbindungsbindung hält; `hve-turn-guard`, das vor der nächsten Stufe den
  Handoff der vorigen und nach jedem Handoff den Abschlussnachweis des Squad-Zugs
  einfordert; `hve-action-gate`, das vor folgenreichen
  Befehlen beschriebener Clouds, `terraform destroy` und `tofu apply`/`destroy` nachfragt
- MCP-Server `ado` (Azure DevOps), der nur für eine gewählte Verbindungsbindung läuft und
  sonst keine Werkzeuge hat
- MCP-Server `cloud`, der den Server einer beschriebenen Cloud für eine gewählte Bindung
  startet und sonst keine Werkzeuge hat (keine Cloud eingebaut, siehe `clouds/README.md`)
- `squad-ps`: Hilfsbefehl, der die Squad-PowerShell-Skripte startet
- Alle 13 Packs (`aks`, `aws`, `power-platform`, `fabric`, `foundry` usw.) als Profil-Ergänzung

## Optional

- Python 3 und Node.js für einzelne Skills; Azure CLI, Bicep oder Terraform für die
  Azure-Rollen. Deployer, As-Built Author und Azure Diagnose brauchen zuerst ein
  verbundenes Azure-Ziel (`hve-squad:squad-connection-setup`).
- Eine Azure-DevOps-Bindung für den mitgelieferten Server `ado` (siehe unten) und eigene
  MCP-Server namens `github` und `microsoft-docs` für Agenten, die GitHub oder Microsoft Learn
  direkt abfragen. `github` müssen Squad-Agenten freigegeben bekommen (`HVE_SQUAD_MCP_ALLOW=github`).

## Packs

Die Rollen der Packs sind enthalten. Zusätzliche Skills und extern gepflegte Agenten
installiert der Coordinator nach Rückfrage:

- **Pack-Skills** mit der APM-CLI (`pip install apm-cli`) nach `.claude/skills/`. Gab es den
  Ordner beim Sitzungsstart schon, sind sie sofort nutzbar, sonst nach einem Neustart.
- **Externe Agenten** (AWS, QA, GitHub Actions Expert, Power Platform, M365) aus
  `github/awesome-copilot` nach `.claude/agents/`, umgebaut für Claude Code. Danach
  `claude --continue`, weil Claude Code Agenten nur beim Start lädt.

## Verbindungen

Squad-Agenten arbeiten nicht mit deinen Anmeldungen, sondern mit Verbindungsbindungen
(`hve-squad:squad-connection-setup` legt sie an):

- **Azure DevOps** über den mitgelieferten Server `ado`. Er startet nur, wenn
  `HVE_SQUAD_ADO_BINDING=<bindingId>` und die Token-Variable der Bindung gesetzt sind, und
  prüft jeden Aufruf gegen Rolle, Operation und Projekt.
- **`az`, `azd`, `gh`** laufen mit dem eigenen Konfigurationsordner der Bindung
  (`squad-ps Test-SquadClaudeConnection.ps1 -CliLogin <bindingId>` zeigt ihn). Ohne Bindung
  fragt Claude Code nach.
- **Weitere Clouds** beschreibst du selbst mit einer Datei in `~/.claude/hve-squad/clouds/`
  (Format in `clouds/README.md`). Ihre CLI behandelt der Hook wie `az`, ihren MCP-Server
  startet `cloud` mit `HVE_SQUAD_CLOUD_BINDING=<bindingId>`. Die Bindung ist ein
  `generic-mcp`-Eintrag in `connections.json`, den auch Copilot versteht.
- **Andere MCP-Server** und claude.ai-Konnektoren sind für Squad-Agenten gesperrt, außer
  Microsoft Learn und Servern in `HVE_SQUAD_MCP_ALLOW`.

`HVE_SQUAD_CONNECTION_GATE=off` schaltet das ab. Deine eigene Sitzung ist nie betroffen.

## Kosten

Kosten pro Agent liefert Claude Code selbst über OpenTelemetry, wenn du es einschaltest
(`CLAUDE_CODE_ENABLE_TELEMETRY=1`, Ziel frei wählbar; `OTEL_LOG_TOOL_DETAILS=1` für echte
Agentennamen in `agent.name`). Profil oder Pack eines Laufs taggst du beim Start mit
`OTEL_RESOURCE_ATTRIBUTES`. Das Plugin setzt keine Telemetrie-Variablen. Die Kostenspalten im
Squad-Ledger sind Schätzungen nach Copilot-Preisen, keine Kosten.

## Nicht enthalten

`routing=ranked|economy|manual`, `cost-ceiling`, Federation, Connectoren, Watch Mode,
Squad Studio. Rules werden nicht eingeblendet wie in
Copilot: Der Hook weist eine Änderung ab, bis der Agent die passenden Rules gelesen hat.

Lizenzen: überwiegend MIT; 28 Skills stehen ganz oder teilweise unter CC BY, CC BY-SA,
Apache 2.0 oder OGL v3.0 und sind unverändert übernommen. Siehe `PORT-NOTICE.md`.
