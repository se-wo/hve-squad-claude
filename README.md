# hve-squad-claude

> **English summary:** Unofficial conversion of the GitHub Copilot plugin
> [microsoft/hve-squad](https://github.com/microsoft/hve-squad) into a Claude Code plugin
> (all eleven profiles, no packs). Install with `/plugin marketplace add se-wo/hve-squad-claude` and
> `/plugin install hve-squad@hve-squad-claude`; needs PowerShell 7.4+. Not affiliated with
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
z. B. RPI, Code Review, Security Planner, PRD Builder). **Packs** wie `aks` oder
`power-platform` sind nicht enthalten.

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
| `adapter/hooks/claude-adapter.sh` | übersetzt Ein- und Ausgabe der Upstream-Hooks; verwirft „allow“, damit normale Rückfragen erhalten bleiben |
| `adapter/bin/squad-ps` | startet die Squad-PowerShell-Skripte aus dem installierten Plugin |
| `adapter/plugin-README.md` | README im Plugin |
| `tests/smoke.sh` | Offline-Test der Skriptschicht und der Hooks, ohne Modellaufrufe |
| `dist/plugins/hve-squad/` | erzeugtes Plugin; wird mit eingecheckt, denn Claude Code installiert direkt aus dem Repo |
| `.gitattributes` | erzwingt LF-Zeilenenden, sonst brechen die Shell-Skripte bei Windows-Checkouts |
| `.github/workflows/ci.yml` | baut neu, prüft, dass `dist/` dem Build entspricht, validiert und startet den Smoke-Test |

## Bauen

Voraussetzungen: PowerShell 7.4+, git, jq (für den Test).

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

Voraussetzung auf jedem Rechner, der das Plugin nutzt: PowerShell 7.4+ (`pwsh`) im PATH.

Je nach Rolle zusätzlich:

- **Python 3** und **Node.js** für einzelne Skills (z. B. Diagramme, Code-Review-Skripte).
- **Azure CLI** (`az`), Bicep oder Terraform für die Azure-Rollen in `azure`, `operations`
  und `full`. Deployer, As-Built Author und Azure Diagnose arbeiten erst, wenn ein
  Azure-Ziel verbunden ist (Agent `hve-squad:squad-connection-setup`).
- Optional **MCP-Server** mit den Namen `github`, `ado` (Azure DevOps) und
  `microsoft-docs` (Microsoft Learn). Ohne sie arbeiten Functional Planner, Backlog
  Manager und einige andere nur eingeschränkt.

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
   stehen im Skill `hve-squad:hve-rules`. Die Agenten werden angewiesen, ihn vor dem Schreiben
   einer Datei zu prüfen.
4. **Skills mit anderer Lizenz als MIT** werden unverändert kopiert; in ihnen werden keine Pfade
   umgeschrieben.
5. **Vier Parser-Patches** in `SquadCoordinator.psm1`, `Write-SquadHandoff.ps1` und
   `Resolve-SquadModelRoute.ps1`, damit sie `squad-name`/`squad-model` lesen. Jeder Patch prüft,
   dass seine Stelle genau einmal vorkommt; ändert sich Upstream, bricht der Build ab statt still
   falsch zu bauen.
6. **Host-Hinweise** am Ende jedes Agenten.
7. **Drei Hooks** über den Adapter: `impactful-action-gate` (fragt vor `git push`, Deploy, Merge,
   `rm -rf` usw.), `state-write-guard` (verweigert das Überschreiben von `decisions.md` und
   History-Dateien), `session-start-check`.

## Live-Läufe

Mit `claude -p`, Sonnet und vorher angelegtem Squad, je in einem kleinen Testrepo:

| Profil | Auftrag | Ablauf | Ergebnis | Kosten |
| --- | --- | --- | --- | --- |
| `product` | PRD für wiederkehrende Aufgaben | Researcher, Lead, PRD Builder, Functional Planner, Reviewer, dann Nacharbeit | PRD, Work Items, Review | 2,32 $ |
| `security` | `auth.py` härten (MD5, Vergleich ohne konstante Zeit, Path Traversal) | Researcher, Lead, Implementor, Reviewer, Nacharbeit, zweites Review | scrypt mit PBKDF2-Fallback, `compare_digest`, Namens-Allowlist; 56 Tests grün | 3,56 $ |

Beim Security-Lauf hat der Lead den Auftrag als Implementierung geplant. Den Security
Planner hat er deshalb nicht beauftragt, obwohl er im Team steht. Ein Assessment wie
„Prüf das Repo gegen OWASP“ würde ihn ansprechen; das ist noch nicht live getestet.

## Grenzen dieser Version

- Keine Packs und keine extern installierten Rollen (`qa-engineer`, `release-engineer`, AWS).
- Rules wirken nicht automatisch wie in Copilot, sondern nur, wenn ein Agent den Skill
  `hve-rules` liest.
- Kein Modellrouting (`ranked`/`economy`/`manual`), kein Kostendeckel, keine Federation,
  keine Connectoren, kein Watch Mode.
- Der Verbrauchs-Ledger nutzt Schätzwerte: `SquadUsage.psm1` liest Copilot-Sitzungsprotokolle,
  die es in Claude Code nicht gibt. Ein Adapter für Claude-Transkripte fehlt noch. Im Testlauf
  schätzte der Ledger etwa 7,39 $; tatsächlich kostete der Lauf 0,82 $.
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
