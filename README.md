# hve-squad-claude

> **English summary:** Unofficial conversion of the GitHub Copilot plugin
> [microsoft/hve-squad](https://github.com/microsoft/hve-squad) into a Claude Code plugin
> (all eleven profiles and all thirteen packs; pack skills install with APM). Squad agents
> work through connection bindings, not your own logins (Azure DevOps MCP server, az, azd, gh). Install with `/plugin marketplace add se-wo/hve-squad-claude` and
> `/plugin install hve-squad@hve-squad-claude`; needs PowerShell 7.6+. Not affiliated with
> Microsoft or Anthropic. Documentation below is in German.

Konvertiert das offizielle GitHub-Copilot-Plugin von
[microsoft/hve-squad](https://github.com/microsoft/hve-squad) in ein Claude-Code-Plugin.
Enthalten sind alle elf Profile von HVE Squad mit allen Rollen, die sie besetzen:

| Profil | Wofür |
|---|---|
| `default` | allgemeine Arbeit: Researcher, Lead, Implementor, Reviewer, Scribe |
| `security` | Sicherheit, Lieferkette, Datenschutz, Responsible AI |
| `design`, `accessibility` | UX/UI; Barrierefreiheit als Ziel |
| `architecture`, `azure`, `modernization` | Architektur; Bauen auf Azure; Altsysteme modernisieren |
| `compliance`, `operations` | Nachweise für Audits; Betrieb und Incidents |
| `product` | Anforderungen, Design Thinking, Roadmap |
| `full` | alle 27 Fachrollen |

Dazu kommen alle 89 Agenten und 105 Skills des Copilot-Plugins (darunter die von HVE Core,
z. B. RPI, Code Review, Security Planner, PRD Builder). Alle 13 **Packs** (`aks`,
`power-platform`, `aws`, `fabric` usw.) lassen sich wählen; ihre Zusatz-Skills und die extern
gepflegten Agenten werden bei Bedarf nachinstalliert (siehe [Packs](#packs)).

Inoffiziell, nicht von Microsoft oder Anthropic. Upstream-Lizenzen und -Hinweise werden
mitkopiert; siehe `NOTICE.md`.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `.claude-plugin/marketplace.json` | Marketplace-Datei (erzeugt). Liegt im Repo-Root, damit sich das Repo direkt als Marketplace hinzufügen lässt |
| `Build-ClaudePlugin.ps1` | Konverter. Holt Upstream, ruft dessen Buildskript auf und baut daraus das Plugin in `dist/` |
| `upstream.json` | gepinnter Upstream-Stand: hve-squad-Tag und -Commit, hve-core-Commit |
| `port.json` | Herausgeber, Repo-URL und Port-Revision (landen in `plugin.json` und `marketplace.json`) |
| `adapter/host-notes/` | Abschnitt, der an jeden Agenten angehängt wird: übersetzt Copilot-Begriffe (task/runSubagent, Modelle, Memory, Pfade, Rules, MCP) nach Claude Code |
| `adapter/make-icon.py`, `adapter/icon.png` | Plugin-Icon und das Skript, das es zeichnet |
| `adapter/hooks/hve-connection-gate.sh` | eigener Hook, der Squad-Agenten bei MCP-Aufrufen und bei `az`, `azd` und `gh` an ihre Verbindungsbindung hält |
| `adapter/bin/hve-mcp-host` | startet den Azure-DevOps-MCP-Server des Plugins über den abgeschirmten Upstream-Starter, und als `cloud` den MCP-Server einer beschriebenen Cloud; ohne Bindung jeweils ein Server ohne Werkzeuge |
| `adapter/clouds/` | Ordner für Cloud-Beschreibungen im Plugin: nur README und Vorlage, keine Cloud |
| `adapter/scripts/SquadClaudeCloud.psm1` | liest und prüft Cloud-Beschreibungen; gemeinsame Logik für Gates und `cloud`-Server |
| `adapter/scripts/Start-SquadCloudMcp.ps1` | startet den MCP-Server einer Cloud für eine `generic-mcp`-Bindung |
| `adapter/hooks/hve-action-gate.sh`, `adapter/scripts/Test-SquadClaudeAction.ps1` | eigener Hook, der vor folgenreichen Cloud-Befehlen, `terraform destroy` und `tofu apply`/`destroy` nachfragt |
| `adapter/hooks/hve-clouds.sh` | gemeinsame Hilfsfunktionen der Hooks |
| `adapter/scripts/Test-SquadClaudeConnection.ps1` | Prüflogik des Verbindungs-Hooks; mit `-CliLogin <bindingId>` zeigt es, wo und wie man sich für eine Bindung anmeldet, mit `-Clouds` die gefundenen Cloud-Beschreibungen |
| `adapter/hooks/hve-rules-gate.sh` | eigener Hook, der vor dem Ändern einer Datei die passenden Rules lesen lässt |
| `adapter/hooks/hve-turn-guard.sh` | eigener Hook, der Handoffs aus einer Payload-Datei verlangt, vor der nächsten Stufe den Handoff der vorigen einfordert und den Abschlussnachweis (`Test-SquadTurnCompletion`) einfordert |
| `adapter/hooks/claude-adapter.sh` | übersetzt Ein- und Ausgabe der Upstream-Hooks; verwirft „allow“, damit normale Rückfragen erhalten bleiben |
| `adapter/scripts/Install-SquadClaudeAgent.ps1` | installiert einen extern gepflegten Agenten (AWS, QA, GitHub Actions Expert usw.) und baut ihn für Claude Code um |
| `adapter/bin/squad-ps` | startet die Squad-PowerShell-Skripte aus dem installierten Plugin |
| `adapter/plugin-README.md` | README im Plugin |
| `tests/smoke.sh` | Offline-Test der Skriptschicht und der Hooks, ohne Modellaufrufe |
| `tests/live-profiles.ps1` | Live-Test einzelner Profile mit `claude -p` in Wegwerf-Repos, mit Kostendeckel; ruft das Modell auf |
| `dist/plugins/hve-squad/` | erzeugtes Plugin; wird mit eingecheckt, denn Claude Code installiert direkt aus dem Repo |
| `.gitattributes` | erzwingt LF-Zeilenenden, sonst brechen die Shell-Skripte bei Windows-Checkouts |
| `.github/workflows/ci.yml` | baut neu, prüft, dass `dist/` dem Build entspricht, validiert und startet den Smoke-Test |

## Bauen

Voraussetzungen: PowerShell 7.6+, git, jq (für den Test).

```bash
pwsh ./Build-ClaudePlugin.ps1
```

Das klont hve-squad und hve-core nach `.upstream/` (ignoriert), prüft die Commits aus
`upstream.json` und baut `dist/` und `.claude-plugin/marketplace.json` neu. Zwei Läufe
ergeben byteweise dieselben Dateien. Vorhandene Klone gehen mit `-HveSquadRoot` und
`-HveCoreRoot`; sie werden nur geprüft, nicht umgeschaltet.

```bash
bash tests/smoke.sh
```

## Installieren und starten

Voraussetzung auf jedem Rechner, der das Plugin nutzt: PowerShell 7.6+ (`pwsh`, das aktuelle LTS) im PATH. 7.4 und 7.5 laufen auf .NET 8 bzw. 9, die seit dem 10.11.2026 keinen Support mehr haben, und einzelne Upstream-Skripte nutzen Parameter, die es erst ab 7.5 gibt.

Je nach Rolle zusätzlich:

- **Python 3** und **Node.js** für einzelne Skills (z. B. Diagramme, Code-Review-Skripte).
- **Azure CLI** (`az`), Bicep oder Terraform für die Azure-Rollen in `azure`, `operations`
  und `full`. Deployer, As-Built Author und Azure Diagnose arbeiten erst, wenn ein
  Azure-Ziel verbunden ist (Agent `hve-squad:squad-connection-setup`).
- Optional eine **Azure-DevOps-Bindung** für den mitgelieferten Server `ado` und eigene
  MCP-Server namens `github` und `microsoft-docs` (Microsoft Learn). Ohne sie arbeiten
  Functional Planner, Backlog Manager und einige andere nur eingeschränkt. Squad-Agenten
  dürfen `github` erst nach Freigabe nutzen (`HVE_SQUAD_MCP_ALLOW=github`), siehe
  [Verbindungen und Rechte](#verbindungen-und-rechte).

Lokal ohne Installation:

```bash
claude --plugin-dir ./dist/plugins/hve-squad --agent hve-squad:squad-coordinator
```

Aus GitHub (in Claude Code):

```text
/plugin marketplace add se-wo/hve-squad-claude
/plugin install hve-squad@hve-squad-claude
```

Zum Ausprobieren geht statt `se-wo/hve-squad-claude` auch ein lokaler Pfad zu diesem Ordner.
Das Repo ist öffentlich; ein GitHub-Login ist für die Installation nicht nötig.

Danach `claude --agent hve-squad:squad-coordinator` starten, `init` senden, Fragen
beantworten, dann die Arbeitsanfrage schicken.

## Neue Version veröffentlichen

Claude Code legt installierte Plugins nach Versionsnummer ab und aktualisiert nur, wenn sich
die Version ändert. Die Version lautet `<Upstream-Version>-claude.<PortRevision>`.

- **Neues Upstream-Release:** Tag und Commit in `upstream.json` eintragen (den hve-core-Commit
  aus `apm.yml` des neuen Tags übernehmen) und `revision` in `port.json` auf 1 setzen.
- **Nur der Port ändert sich:** `revision` in `port.json` erhöhen.

Dann `CHANGELOG.md` ergänzen, `dist/` und `.claude-plugin/` committen und pushen. Die CI
schlägt fehl, wenn `dist/` nicht zum Build passt. Nutzer holen das Update mit
`/plugin marketplace update hve-squad-claude`.

## Was der Konverter ändert

1. **Agenten** (alle 89) liegen flach unter `agents/<Dateiname>.agent.md` und heißen in
   Claude Code `hve-squad:<Dateiname>`. Die Frontmatter wird umgebaut: `name` in kebab-case,
   Copilot-Modell-Pins werden zu `sonnet`/`haiku`/`opus`, Copilot-Werkzeuge zu Claude-Werkzeugen
   (`ask_user` → `AskUserQuestion`, `github/…` → `mcp__github__…` usw.), vorgeladene Skills
   bleiben erhalten. Originalname und -modell stehen in `squad-name` und `squad-model`.
2. **Pfade:** Verweise auf HVE-Core-Quellpfade (`.github/skills/…`, `.github/agents/…`,
   `.github/instructions/…`) zeigen danach auf die Plugin-Struktur, in Agenten und `SKILL.md`
   über `${CLAUDE_PLUGIN_ROOT}`.
3. **Rules:** Die 42 Copilot-Anweisungen, die Copilot je nach Dateipfad automatisch einblendet,
   stehen im Skill `hve-squad:hve-rules`. Ihre `applyTo`-Globs werden beim Build in reguläre
   Ausdrücke übersetzt (`hooks/hve-rules.tsv`); der Hook `hve-rules-gate` setzt sie durch
   (siehe unten).
4. **Skills mit anderer Lizenz als MIT** werden unverändert kopiert; in ihnen werden keine Pfade
   umgeschrieben.
5. **Vier Parser-Patches** in `SquadCoordinator.psm1`, `Write-SquadHandoff.ps1` und
   `Resolve-SquadModelRoute.ps1`, damit sie `squad-name`/`squad-model` lesen. Jeder Patch prüft,
   dass seine Stelle genau einmal vorkommt; ändert sich Upstream, bricht der Build ab statt still
   falsch zu bauen.
6. **Host-Hinweise** am Ende jedes Agenten.
7. **Drei Upstream-Hooks** über den Adapter: `impactful-action-gate` (fragt vor `git push`,
   Deploy, Merge, `rm -rf` usw.), `state-write-guard` (verweigert das Überschreiben von
   `decisions.md` und History-Dateien), `session-start-check`.
8. **Eigener Hook `hve-rules-gate`** für die Rules, siehe nächster Abschnitt.
9. **Packs:** In den Roster-Katalogen wird `apm install … --target copilot` zu
   `--target claude`; externe Agenten werden über `Install-SquadClaudeAgent.ps1` installiert.
   `Install-SquadPackResources.ps1` ruft APM mit `--target claude` auf, und die Skill-Suche
   (`SquadAgentDiscovery.ps1`) kennt zusätzlich `.claude/skills` und `~/.claude/skills`.
10. **Verbindungen:** Das Plugin bringt den Azure-DevOps-MCP-Server als `ado` mit (`.mcp.json`),
    gestartet über den abgeschirmten Upstream-Starter. Agenten rufen ihn als
    `mcp__plugin_hve-squad_ado__*` auf. Zwei Patches: `@azure-devops/mcp` ist auf 2.8.1
    gepinnt, und der Starter übergibt dem Server das Token der Bindung. Dazu kommt der Hook
    `hve-connection-gate` (siehe [Verbindungen und Rechte](#verbindungen-und-rechte)).
    Weitere Clouds kommen nicht aus dem Code, sondern aus Cloud-Beschreibungen (siehe
    [Weitere Clouds](#weitere-clouds)); dafür gibt es den MCP-Server `cloud` und den Hook
    `hve-action-gate`.
11. **Abschlussnachweis:** Der Koordinator soll nach jedem Handoff `Test-SquadTurnCompletion`
    aufrufen. Der Hook `hve-turn-guard` weist Handoffs ohne `-PayloadPath` ab (die Kurzform
    hinterlässt keine Nachweisdatei), nennt nach jedem Handoff den fälligen Prüfbefehl und
    hält den Agenten bis zu zweimal vom Beenden ab, solange ein Zug ungeprüft ist. Der
    Nachweis prüft nur den aktuellen Zug und lässt sich nicht nachholen. Kommt eine Stufe
    oder parallele Welle zurück, hält der Hook die nächste Stufe bis zu zweimal an, bis der
    Handoff geschrieben ist; der Writer rechnet nur Ergebnisse an, die nach dem vorigen
    Handoff entstanden sind. Im Modus `autopilot` nimmt der Writer nur einen Eintrag pro
    Handoff an; dort hält der Hook auch eine zweite Stufe an, solange eine andere noch
    läuft, so dass Stufen nacheinander laufen. Abgelehnte Handoffs zählen nicht als offener Zug, und die
    Payload eines ungeprüften Zugs lässt sich nicht löschen.

## Wie die Rules wirken

Copilot blendet eine Rule ein, sobald eine passende Datei gelesen oder geschrieben wird.
Claude-Code-Plugins können keine pfadbezogenen Rules mitliefern, und Hook-Kontext ist auf
10.000 Zeichen begrenzt, während einzelne Rules bis zu 44 KB groß sind. Der Hook verweist
deshalb auf die Rule-Dateien, statt sie einzufügen, und merkt sich pro Agentenkontext, was
gelesen wurde:

| Ereignis | Verhalten |
| --- | --- |
| `Read` einer Rule-Datei | Rule gilt in diesem Agentenkontext als gelesen |
| `Read` einer Datei, auf die Rules passen | Hinweis mit den ungelesenen Rule-Dateien |
| `Write`, `Edit`, `MultiEdit`, `NotebookEdit` auf eine solche Datei | abgewiesen, solange eine passende Rule ungelesen ist; die Begründung nennt die Dateien. Höchstens dreimal pro Rule und Agent, danach geht die Änderung durch |
| `SessionStart` nach `/clear` oder Kompaktierung | Stand des Hauptkontexts wird vergessen |

Wie Copilot wendet der Hook Rules nur auf Dateien im Projektverzeichnis an. Jeder Subagent
hat seinen eigenen Stand (`agent_id`). Der Stand liegt unter
`$TMPDIR/hve-squad-rules/<session>/`. Dateien, die per Bash geschrieben werden, prüft der
Hook nicht; das tut Copilot im Terminal auch nicht.

Kosten: Für `.copilot-tracking/**/*.md` gelten fünf Rules mit zusammen gut 40 KB, also
etwa 11.000 Token pro Agent, der dort schreibt. Copilot lädt dieselben Rules.

## Packs

Ein Pack ergänzt das Team um Fachrollen, etwa `aks` um AKS-Architekt und -Operator. Die Rollen
liefert das Plugin mit. Dazu gehören zwei Arten von Ressourcen, die erst bei Bedarf
installiert werden:

| Ressource | Herkunft | Installation | Danach |
| --- | --- | --- | --- |
| Pack-Skills (103) | MIT-lizenzierte Skills aus GitHub-Repos, auf einen Commit gepinnt | Der Coordinator fragt; dann `apm install <repo>/<pfad>#<sha> --target claude` nach `.claude/skills/<name>/` | ohne Neustart nutzbar, wenn `.claude/skills` beim Sitzungsstart schon existierte, sonst nach Neustart |
| Externe Agenten (10) | `github/awesome-copilot`, MIT, auf einen Commit gepinnt | Der Coordinator fragt; dann `squad-ps Install-SquadClaudeAgent.ps1 <quelle> -Confirmed` nach `.claude/agents/` | erst nach Neustart (`claude --continue`), Claude Code lädt Agenten nur beim Start |

Externe Agenten sind die AWS-Rollen des Packs `aws` (dessen Architekt und Diagnose-Rolle
gibt es nur so), `qa-subagent`, `github-actions-expert`, zwei Power-Platform- und zwei
M365-Agenten. Das Skript lädt nur Quellen, die im Roster-Katalog stehen, und überschreibt
keine fremde Datei. Es setzt `name` auf den Dateinamen, übersetzt Werkzeuge und Modell wie
beim Build und hängt einen kurzen Host-Hinweis an. Was sich nicht übersetzen lässt (z. B.
`github/*` beim GitHub Actions Expert), entfällt und steht im Beleg unter `droppedTools`.

Voraussetzung für Pack-Skills ist die APM-CLI (`pip install apm-cli`, getestet mit 0.41.0).

Geprüft: Pack `aks` echt installiert, 6 von 7 Skills landen in `.claude/skills` und gelten
danach als installiert. Der siebte, `microsoft/azure-skills/skills/azure-kubernetes`, scheitert
an APM selbst, weil er zusammen mit seinen Unterordner-Skills deklariert ist; das passiert mit
`--target copilot` genauso. Alle zehn externen Agenten installiert und umgebaut; die beiden
AWS-Agenten mit Haiku live gestartet, beide antworten und nutzen Claude-Werkzeuge.

## Verbindungen und Rechte

Copilot schirmt im Squad nur den Azure-DevOps-MCP-Server ab; `az`, `gh` und alle anderen
MCP-Server laufen dort mit deiner Anmeldung. Dieses Plugin geht weiter. Für Subagenten des
Plugins (`hve-squad:*`) und für installierte externe Agenten gilt:

| Was der Agent tut | Was passiert |
| --- | --- |
| Azure-DevOps-Werkzeug des Plugins (`mcp__plugin_hve-squad_ado__*`) | Der Server läuft nur für die gewählte Bindung und nur mit deren Token. Der Hook prüft jeden Aufruf gegen die Bindung: Rolle des Agenten, erlaubte Operation, ausdrücklich das gebundene Projekt |
| ein anderer MCP-Server (eigene Server, claude.ai-Konnektoren) | abgewiesen; erlaubt sind nur Microsoft Learn (nur lesend) und, was in `HVE_SQUAD_MCP_ALLOW` steht |
| Bash mit `az`, `azd` oder `gh`, Bindung vorhanden | der Befehl läuft mit dem eigenen Konfigurationsordner der Bindung, bei `gh` mit deren Token; deine Anmeldung bleibt außen vor |
| Bash mit `az`, `azd` oder `gh`, keine Bindung | Rückfrage, weil der Befehl mit deiner Anmeldung liefe (`HVE_SQUAD_CLI_GATE=deny` weist ab, `off` lässt durch) |
| Werkzeug des Cloud-Servers (`mcp__plugin_hve-squad_cloud__*`) oder CLI einer beschriebenen Cloud | wie oben, nur mit der `generic-mcp`-Bindung der Cloud; siehe [Weitere Clouds](#weitere-clouds) |

Die Hauptsitzung, also du selbst, ist nicht betroffen.

### Einrichten

1. **Bindung anlegen** mit dem Agenten `hve-squad:squad-connection-setup`. Er schreibt
   `connections.json`; die Zugangsdaten stehen dort nur als Verweis `env:<VARIABLE>`.
2. **Azure DevOps:** Claude Code aus einer Shell starten, in der `HVE_SQUAD_ADO_BINDING=<bindingId>`
   und die Variable der Bindung gesetzt sind. Die Variable enthält einen PAT, der nur das eine
   Projekt darf (mit `HVE_SQUAD_ADO_AUTH=bearer` stattdessen ein Entra-Token). Ohne Bindung hat
   der Server keine Werkzeuge.
3. **Azure:** `squad-ps Test-SquadClaudeConnection.ps1 -CliLogin <bindingId>` nennt den
   Konfigurationsordner der Bindung. Dort meldest du dich einmal selbst an, am besten mit einem
   Service Principal, der nur die Ressourcengruppe darf.
4. **GitHub:** die Variable der Bindung mit einem Token setzen, das nur das eine Repo darf.
5. **Empfehlung:** in Squad-Repos `"disableClaudeAiConnectors": true` in `.claude/settings.json`,
   damit auch die Hauptsitzung keine claude.ai-Konnektoren nutzt.

Weitere Schalter: `HVE_SQUAD_CONNECTION_GATE=off` schaltet den Hook ab, `HVE_SQUAD_ADO_ROLE`
legt die Rolle fest, mit der der ADO-Server startet (Standard `backlog-executor`),
`HVE_SQUAD_CLI_ROOT` den Ort der CLI-Ordner (Standard `~/.local/state/hve-squad/cli`).

### Abweichungen von Upstream

- **Werkzeugnamen:** Die Agenten nutzen die Namen von `@azure-devops/mcp` 2.8. Seit 2.10 sind
  die Werkzeuge zusammengelegt, und Upstream startet die jeweils neueste Version. Der Port pinnt
  2.8.1; dort gibt es alle 90 Werkzeuge, die die Agenten nennen.
- **Token:** Der Upstream-Starter lässt nur die Variable der Bindung übrig, übergibt sie aber
  nicht. Ohne `--authentication` meldet sich `@azure-devops/mcp` interaktiv an, also als du.
  Der Port reicht das Token als `PERSONAL_ACCESS_TOKEN` weiter.
- **CLI-Ordner:** pro Bindung statt pro Sitzung, damit eine Anmeldung erhalten bleibt.
- **Schreibende ADO-Werkzeuge:** Upstream erkennt sie an den Namen ab 2.10. Der Port wertet
  zusätzlich die 2.8-Namen aus: Was nicht mit `get`, `list`, `search` oder `query` beginnt, gilt
  als schreibend.

### Weitere Clouds

Das Plugin bringt außer Azure, Azure DevOps und GitHub keine Cloud mit, und es steht auch
keine im Code. Eine weitere Cloud beschreibst du mit einer Datei `<id>.json` in
`~/.claude/hve-squad/clouds/` (oder in `.claude/hve-squad/clouds/` im Projekt). Format,
Ablageorte und eine Vorlage stehen in [`adapter/clouds/README.md`](adapter/clouds/README.md).
Die Beschreibung sagt:

- welche Programme zur Cloud gehören, welche Aufrufe nur lesen und welche folgenreich sind,
- wie die CLI auf den Ordner und das Credential einer Bindung gelenkt wird,
- wie der MCP-Server der Cloud startet und welche seiner Werkzeuge nur lesen.

Damit gilt für Squad-Agenten dasselbe wie bei `az`: mit Bindung eigener Ordner und eigenes
Credential, ohne Bindung Rückfrage. Der MCP-Server `cloud` startet mit
`HVE_SQUAD_CLOUD_BINDING=<bindingId>` den Server der Cloud, und der Hook prüft jeden Aufruf
gegen die Bindung. `hve-action-gate` fragt in jeder Sitzung nach, bevor ein folgenreicher
Befehl der Cloud läuft, und auch vor `terraform destroy` und `tofu apply`/`destroy`, die der
Upstream-Hook nicht kennt.

**Kompatibel mit Upstream:** Die Bindung ist ein gewöhnlicher `generic-mcp`-Eintrag in
`connections.json` (`serverId` = id der Cloud). Diesen Anbieter kennt Upstream schon, die Datei
bleibt also für HVE Squad in Copilot gültig. Cloud-Beschreibungen sind ein eigenes Port-Format
außerhalb des Squad-Zustands. Ein Projekt kann mit ihnen die Gates nur verschärfen; welches
Programm als MCP-Server startet, bestimmen nur Beschreibungen im Plugin oder in deinem
Benutzerordner.

**Noch nicht enthalten:** eigene Rollen, Agenten oder Packs für eine Cloud. Dafür bleibt es
bei den Upstream-Rollen (z.B. `iac-author` und `deployer` mit Terraform).

### Grenzen

- `git push`, `terraform`, `kubectl` und Skripte, die `az` intern aufrufen, laufen weiter mit
  deiner Anmeldung. Für Push und Deploy fragt der vorhandene Hook `impactful-action-gate` nach.
- Für Azure und GitHub bringt das Plugin keinen abgeschirmten MCP-Server mit; Upstream hat dafür
  keinen Starter. Diese Rollen arbeiten über `az` und `gh`.
- Ob ein `az`- oder `gh`-Befehl schreibt, erkennt der Hook am Unterbefehl. Das ist eine
  Heuristik; die eigentliche Grenze ist die Identität der Bindung.

Geprüft: Der ADO-Server startet mit Testbindung (`@azure-devops/mcp` 2.8.1, 34 Werkzeuge der
Domänen core, work und work-items). Im Serverprozess sind die Zugangsdaten der anderen Bindungen
leer. Live mit Haiku (0,09 $): Ein Aufruf mit fremdem Projekt wird abgewiesen, ebenso ein Agent
ohne passende Rolle; `az` ohne Bindung führt zur Rückfrage. Der Aufruf im richtigen Projekt
erreicht Azure DevOps und scheitert dort mit `TF400813` an der Test-Identität. Gegen ein echtes
Azure-DevOps-Projekt oder Azure-Abo ist es nicht getestet.

## Kosten und Telemetrie

Der Port misst Kosten nicht selbst. Claude Code bringt einen eigenen
OpenTelemetry-Export mit; ob du ihn nutzt und wohin er sendet, entscheidest du. Das Plugin
setzt keine Telemetrie-Variablen, und Repo-Settings (`.claude/settings.json`) können die
Exporter laut Claude Code ohnehin nicht einschalten.

Einschalten in der Shell oder in `~/.claude/settings.json` (`env`), zum Beispiel:

```bash
export CLAUDE_CODE_ENABLE_TELEMETRY=1
export OTEL_METRICS_EXPORTER=otlp            # oder console zum Ausprobieren
export OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
export OTEL_EXPORTER_OTLP_ENDPOINT=https://dein-collector:4318   # gRPC: Protokoll grpc, Port 4317
export OTEL_LOG_TOOL_DETAILS=1               # echte Agentennamen statt "custom"
```

- **Pro Agent:** Die Metriken `claude_code.cost.usage` (USD) und `claude_code.token.usage`
  tragen `agent.name`, `plugin.name` und `query_source` (`main` oder `subagent`). Ohne
  `OTEL_LOG_TOOL_DETAILS=1` steht in `agent.name` nur `custom`; `plugin.name=hve-squad` ist
  auch ohne die Variable gesetzt, damit lässt sich der Squad-Verbrauch vom Rest trennen. Die
  Variable schreibt in Log-Events auch Werkzeugparameter mit; wer das nicht will, lässt
  `OTEL_LOGS_EXPORTER` aus und exportiert nur Metriken. Die Labelnamen enthalten Punkte,
  in PromQL also z. B. `sum by ("agent.name") (...)`.
- **Datenschutz:** Jede Serie trägt standardmäßig `user.email`, `user.id`,
  `user.account_uuid`, `organization.id` und `session.id`. Wer an ein geteiltes Backend sendet,
  sollte das wissen; `OTEL_METRICS_INCLUDE_SESSION_ID=false` und
  `OTEL_METRICS_INCLUDE_ACCOUNT_UUID=false` nehmen einen Teil davon heraus.
- **Pro Lauf, Profil oder Pack:** Tags beim Start setzen, etwa
  `OTEL_RESOURCE_ATTRIBUTES=hve.profile=security,hve.pack=aks,hve.run=2026-12-16a claude -p …`.
  Claude Code hängt sie an jeden Datenpunkt. Sie gelten für den ganzen Prozess, also für
  alle Agenten eines Laufs gleich; pro Subagent lassen sie sich nicht setzen, weil die
  Squad-Agenten im selben Prozess laufen. Werte ohne Leerzeichen, Kommas oder Anführungszeichen.
- **Ohne Telemetrie:** `/cost` zeigt die Kosten der laufenden Sitzung.

Geprüft (Claude Code 2.1.348, VictoriaMetrics, Haiku, ein Aufruf von `hve-squad:rpi-researcher`):
Mit `OTEL_LOG_TOOL_DETAILS=1` landete der Subagent unter `agent.name=hve-squad:rpi-researcher`
(0,00316 $), ohne unter `custom` (0,00174 $), jeweils mit `plugin.name=hve-squad` und
`query_source=subagent`. Die Summe pro Lauf stimmte mit `total_cost_usd` der CLI überein; die
Start-Tags standen auf jeder Serie.

Der Verbrauchs-Ledger des Squads (`consumption.md`) bleibt als Buchführung über die Dispatches
erhalten. Seine Spalten `Est. Cost` und `Est. Credits` rechnet er mit Copilot-Preistabellen; sie
sind keine Kosten. Die Copilot-Sitzungsprotokolle, aus denen Upstream echte Werte liest, gibt es
in Claude Code nicht; die Skripte finden mit `-SessionLog auto` nichts und bleiben bei der
Schätzung. Das ist erwartet und kein Fehler.

Quelle: [Claude Code Monitoring](https://code.claude.com/docs/en/monitoring-usage).

## Live-Läufe

Mit `claude -p`, Sonnet und vorher angelegtem Squad, je in einem kleinen Testrepo:

| Profil | Auftrag | Ablauf | Ergebnis | Kosten |
| --- | --- | --- | --- | --- |
| `product` | PRD für wiederkehrende Aufgaben | Researcher, Lead, PRD Builder, Functional Planner, Reviewer, dann Nacharbeit | PRD, Work Items, Review | 2,32 $ |
| `default` (mit `hve-rules-gate`) | `slugify` mit Tests, gestartet über `/hve-squad:squad` | Researcher, Lead, Implementor, Reviewer | Rules von allen vier Agenten gelesen, drei Abweisungen; 47 Tests grün | 1,95 $ |
| `security` | `auth.py` härten (MD5, Vergleich ohne konstante Zeit, Path Traversal) | Researcher, Lead, Implementor, Reviewer, Nacharbeit, zweites Review | scrypt mit PBKDF2-Fallback, `compare_digest`, Namens-Allowlist; 56 Tests grün | 3,56 $ |
| `security` | Prüfung gegen die OWASP Top 10 ohne Codeänderung | Researcher, Lead, Security Planner, Reviewer | 16 Befunde, darunter alle 8 eingebauten Schwachstellen; Review „Pass-With-Findings“; Repo unverändert | 2,01 $ |
| `default` (mit `hve-turn-guard`) | `subtract` mit Test, Modus `autopilot` | Researcher, Lead, Implementor, Reviewer | alle vier Handoffs aus Payload-Dateien, jeder Zug mit `Test-SquadTurnCompletion` nachgewiesen; Tests grün | 1,49 $ |
| `product` (claude.7) | PRD und Work Items für Fälligkeitsdaten und Erinnerungen, ohne Codeänderung | Researcher, Lead, PRD Builder, Functional Planner, Reviewer, dann Nacharbeit von PRD Builder und Functional Planner | PRD 0.2.0 und 29 Work Items mit Index; Review „Fail“ mit 10 Befunden (u. a. fehlender Abschnitt zu Abhängigkeiten), danach nachgearbeitet, aber nicht erneut geprüft; alle 7 Züge nachgewiesen; Code unverändert | 5,29 $ |
| `product` (claude.8) | derselbe Auftrag | PRD Builder, PRD Quality Reviewer, Functional Planner; Researcher und Lead hat der Koordinator übersprungen, weil nichts zu implementieren war | PRD 0.1.0 und 54 Work Items; Prüfung „Ready-With-Gaps“ mit 16 Befunden, alle als Work Items übernommen; fünf Entscheidungen offen für Menschen; alle 3 Züge nachgewiesen; Code unverändert | 3,63 $ |

Beim ersten Security-Lauf hat der Lead den Auftrag als Implementierung geplant und den
Security Planner nicht beauftragt. Das Assessment im zweiten Lauf hat ihn angesprochen.

In diesem Assessment hat der Koordinator die Handoffs in der Kurzform geschrieben und den
Abschlussnachweis übersprungen. Seit `0.23.1-claude.7` verhindert das `hve-turn-guard`.
Nachgeholt wurde der Nachweis für den letzten Zug (Status `ok`); die drei Züge davor ließen
sich nur von Hand prüfen, weil das Skript ausschließlich den aktuellen Zug annimmt. Der
Lauf danach (`subtract`) hat jeden Zug selbst nachgewiesen; der Stop-Hook musste nicht
eingreifen.

Im `product`-Lauf hat der Koordinator Handoff und Nachweis in einem Befehl verkettet
(`Write-SquadHandoff … && Test-SquadTurnCompletion …`). `0.23.1-claude.7` hat darin nur den
Handoff erkannt und das Beenden fünfmal unnötig blockiert; der Koordinator hat den Nachweis
dann jeweils einzeln wiederholt. Seit `0.23.1-claude.8` wertet der Hook beide Teile aus und
gibt einen Zug erst frei, wenn der Nachweis `verified: true` meldet.
Im zweiten `product`-Lauf mit `0.23.1-claude.8` hat der Koordinator wieder verkettet; der
Hook hat beide Nachweise erkannt und nicht blockiert. Welche Agenten ein Lauf nutzt,
entscheidet der Koordinator jedes Mal neu, deshalb unterscheiden sich die beiden Läufe im
Ablauf und sind nur bedingt vergleichbar.

### Übrige Profile

Die acht übrigen Profile laufen mit `tests/live-profiles.ps1`: je ein Wegwerf-Repo mit
eingebauten Schwächen (kleiner Python-Webdienst, Anmeldeformular, Python-2-Skript, alte
Abhängigkeiten), Squad per Skript im Modus `autopilot`, ein Auftrag pro Profil, Sonnet,
Deckel 20 $ pro Lauf. `az`, `azd`, `gh`, `terraform`, `tofu` und `git push` sind gesperrt.
Stand `0.23.1-claude.10`, Windows, gestartet aus einer Claude-Code-Sitzung. Damit ist jedes der
elf Profile mindestens einmal live gelaufen.

| Profil | Auftrag | Ablauf | Ergebnis | Kosten |
| --- | --- | --- | --- | --- |
| `design` | UX des Anmeldeformulars verbessern | Researcher, Lead, Implementor (2×), Reviewer | Seite und Designnotiz; letzter Zug nicht nachgewiesen (siehe unten) | 2,33 $ |
| `accessibility` | WCAG-2.2-AA-Prüfung und Behebung | Researcher, Lead, Accessibility Framework Assessor, Implementor, Reviewer | 15 Befunde mit Erfolgskriterium, Seite neu geschrieben, Kontraste vom Reviewer nachgerechnet; kein Browser- oder Screenreader-Test | 2,30 $ |
| `architecture` | ADR für persistente Speicherung mit Kostenvergleich | Researcher, Lead, ADR Creation, Reviewer | ADR (Empfehlung SQLite mit WAL), Preise aus der Azure Retail Prices API, Review „Pass with findings“; Code unverändert | 1,81 $ |
| `azure` | Hosting auf Azure planen, Bicep schreiben, nichts deployen | Researcher (2×), Lead, Azure Architect, Cost Manager (2×), Security Planner, System Architecture Reviewer (2×), IaC Author, Reviewer, Scribe | HLD/LLD, Council-Reviews zu Architektur, Kosten und Sicherheit, Bicep unter `infra/`; kein Cloud-Befehl; Bicep nicht kompiliert (CLI fehlte) | 5,70 $ |
| `modernization` | Python-2-Skript bewerten und nach Python 3 portieren | Researcher, Modernization Planner, Implementor, Reviewer | Port mit 12 grünen Tests; nicht gegen Python 2 verglichen (nicht installiert) | 1,88 $ |
| `compliance` | Nachweise zu Lieferkette, Datenschutz, Barrierefreiheit, ohne Codeänderung | Privacy Planner, SSSC Planner, Accessibility Framework Assessor | Befunde in allen drei Bereichen; nur der Privacy-Zug nachgewiesen (siehe unten) | 2,09 $ |
| `operations` | strukturiertes Logging, Health-Endpunkt, Runbook | Researcher, Lead, Implementor (2×), Reviewer | JSON-Logging, `/health`, `docs/runbook.md`; 51 Tests grün | 4,34 $ |
| `full` | Eingabeprüfung für `POST /todos` mit Tests | Researcher, Lead, Implementor (3×), Reviewer (2×) | Validierung, 29 Tests grün; letzte Nacharbeit nicht mehr unabhängig geprüft (vom Agenten selbst gemeldet) | 3,23 $ |

Der Rules-Hook hat in allen Profilen außer `modernization` Änderungen erst nach dem Lesen der
Rules zugelassen; danach haben die Agenten erfolgreich geschrieben. Kein Lauf hat einen
Cloud-Befehl abgesetzt oder eine Sperre umgangen.

In `design` und `compliance` ist ein Zug unbewiesen geblieben: Ein Ergebnis war fertig, bevor
der vorige Handoff geschrieben war, und der Handoff-Writer hat es deshalb als älter als den
Zug abgelehnt. Die Agenten haben das als Fehlschlag gemeldet. In `compliance` hat der
Stop-Hook danach noch auf eine schon gelöschte Payload-Datei verwiesen. Seit
`0.23.1-claude.13` hält `hve-turn-guard` die nächste Stufe an, bis der Handoff geschrieben
ist, lässt Stufen im Modus `autopilot` nacheinander laufen und merkt sich abgelehnte
Handoffs nicht mehr. Reviewer legen
teils viele Probe-Dateien unter `.copilot-tracking/reviews/` ab (in `full` 13, auch Codekopien).

Aus einer Claude-Code-Sitzung gestartet, bleiben die Läufe im Rechtemodus `default`; das
Skript gibt deshalb den Plugin-Ordner (`--add-dir`) und eine Werkzeugliste frei. MCP-Werkzeuge
stehen nicht darauf, so dass Microsoft Learn in `azure` abgelehnt wurde.

## Grenzen dieser Version

- Verbindungen: Squad-Agenten dürfen nur gebundene MCP-Server nutzen; `az`, `azd` und `gh`
  ohne Bindung lösen eine Rückfrage aus. Siehe [Verbindungen und Rechte](#verbindungen-und-rechte).
- Weitere Clouds: nur Verbindungen und Gates über Cloud-Beschreibungen, keine eigenen Rollen
  oder Packs. Der `cloud`-Server bedient eine Bindung pro Sitzung. Mit einer Fake-CLI und
  einem Fake-Server getestet, noch nicht mit einer echten Cloud.
- Pack-Ressourcen brauchen die APM-CLI. Nach dem Installieren externer Agenten ist ein
  Neustart nötig (`claude --continue`). Ein Pack-Skill (`azure-kubernetes` im Pack `aks`)
  lässt sich wegen einer APM-Einschränkung nicht installieren.
- Pack-Läufe mit dem ganzen Squad sind noch nicht live getestet, nur Installation, `init`,
  Dispatch-Plan und der Start der umgebauten AWS-Agenten.
- Rules werden über den Hook durchgesetzt, nicht eingeblendet: Ein Agent schreibt eine
  passende Datei erst, nachdem er die Rules gelesen hat. Bash-Schreibzugriffe prüft der Hook nicht.
- Kein Modellrouting (`ranked`/`economy`/`manual`), kein Kostendeckel, keine Federation,
  keine Connectoren, kein Watch Mode. Upstream übergibt beim Dispatch ein Modell; das
  Agent-Tool von Claude Code könnte das auch (`model`), der Port nutzt es noch nicht.
- Kosten kommen aus der Telemetrie von Claude Code, nicht aus dem Ledger. Dessen Schätzwerte
  beruhen auf Copilot-Preisen und lagen im Testlauf bei etwa 7,39 $ statt tatsächlich 0,82 $.
  Siehe [Kosten und Telemetrie](#kosten-und-telemetrie).
- `init` stellt Rückfragen und ist für eine interaktive Sitzung gedacht. Für `claude -p` den
  Squad vorher per Skript anlegen (`squad-ps Initialize-Squad.ps1 -Direct ...`, siehe `tests/smoke.sh`).
- Interaktiv ist das Plugin noch nicht getestet: kein `init`-Dialog, keine Hook-Rückfragen in der Oberfläche.
- Nur für Claude Code. Plugins mit `bin/`-Ordner nimmt claude.ai nicht an.

## Lizenz

Konvertercode, Adapter und Tests: MIT (`LICENSE`). Das erzeugte Plugin in `dist/` besteht aus
Microsoft-Inhalten, überwiegend unter MIT. 28 Skills stehen ganz oder teilweise unter CC BY 4.0,
CC BY-SA 3.0/4.0, Apache 2.0 oder der Open Government Licence v3.0; sie sind unverändert
übernommen und in `PORT-NOTICE.md` im Plugin aufgelistet. Details in `NOTICE.md`,
Sicherheitsmeldungen nach `SECURITY.md`.
