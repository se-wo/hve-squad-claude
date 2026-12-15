# hve-squad-claude

> **English summary:** Unofficial conversion of the GitHub Copilot plugin
> [microsoft/hve-squad](https://github.com/microsoft/hve-squad) into a Claude Code plugin
> (all eleven profiles and all thirteen packs; pack skills install with APM). Install with `/plugin marketplace add se-wo/hve-squad-claude` and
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
| `adapter/hooks/hve-rules-gate.sh` | eigener Hook, der vor dem Ändern einer Datei die passenden Rules lesen lässt |
| `adapter/hooks/claude-adapter.sh` | übersetzt Ein- und Ausgabe der Upstream-Hooks; verwirft „allow“, damit normale Rückfragen erhalten bleiben |
| `adapter/scripts/Install-SquadClaudeAgent.ps1` | installiert einen extern gepflegten Agenten (AWS, QA, GitHub Actions Expert usw.) und baut ihn für Claude Code um |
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

## Live-Läufe

Mit `claude -p`, Sonnet und vorher angelegtem Squad, je in einem kleinen Testrepo:

| Profil | Auftrag | Ablauf | Ergebnis | Kosten |
| --- | --- | --- | --- | --- |
| `product` | PRD für wiederkehrende Aufgaben | Researcher, Lead, PRD Builder, Functional Planner, Reviewer, dann Nacharbeit | PRD, Work Items, Review | 2,32 $ |
| `default` (mit `hve-rules-gate`) | `slugify` mit Tests, gestartet über `/hve-squad:squad` | Researcher, Lead, Implementor, Reviewer | Rules von allen vier Agenten gelesen, drei Abweisungen; 47 Tests grün | 1,95 $ |
| `security` | `auth.py` härten (MD5, Vergleich ohne konstante Zeit, Path Traversal) | Researcher, Lead, Implementor, Reviewer, Nacharbeit, zweites Review | scrypt mit PBKDF2-Fallback, `compare_digest`, Namens-Allowlist; 56 Tests grün | 3,56 $ |

Beim Security-Lauf hat der Lead den Auftrag als Implementierung geplant. Den Security
Planner hat er deshalb nicht beauftragt, obwohl er im Team steht. Ein Assessment wie
„Prüf das Repo gegen OWASP“ würde ihn ansprechen; das ist noch nicht live getestet.

## Grenzen dieser Version

- Pack-Ressourcen brauchen die APM-CLI. Nach dem Installieren externer Agenten ist ein
  Neustart nötig (`claude --continue`). Ein Pack-Skill (`azure-kubernetes` im Pack `aks`)
  lässt sich wegen einer APM-Einschränkung nicht installieren.
- Pack-Läufe mit dem ganzen Squad sind noch nicht live getestet, nur Installation, `init`,
  Dispatch-Plan und der Start der umgebauten AWS-Agenten.
- Rules werden über den Hook durchgesetzt, nicht eingeblendet: Ein Agent schreibt eine
  passende Datei erst, nachdem er die Rules gelesen hat. Bash-Schreibzugriffe prüft der Hook nicht.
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
