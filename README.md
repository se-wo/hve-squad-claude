# hve-squad-claude

> **English summary:** Unofficial conversion of the GitHub Copilot plugin
> [microsoft/hve-squad](https://github.com/microsoft/hve-squad) into a Claude Code plugin
> (profile `default` only). Install with `/plugin marketplace add se-wo/hve-squad-claude` and
> `/plugin install hve-squad@hve-squad-claude`; needs PowerShell 7.4+. Not affiliated with
> Microsoft or Anthropic. Documentation below is in German.

Konvertiert das offizielle GitHub-Copilot-Plugin von
[microsoft/hve-squad](https://github.com/microsoft/hve-squad) in ein Claude-Code-Plugin.
Diese erste Version deckt das Profil **default** ab: Squad Coordinator mit Researcher,
Lead, Implementor, Reviewer und Scribe.

Inoffiziell, nicht von Microsoft oder Anthropic. Upstream-Lizenzen und -Hinweise werden
mitkopiert; siehe `NOTICE.md`.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `.claude-plugin/marketplace.json` | Marketplace-Datei (erzeugt). Liegt im Repo-Root, damit sich das Repo direkt als Marketplace hinzufügen lässt |
| `Build-ClaudePlugin.ps1` | Konverter. Holt Upstream, ruft dessen Buildskript auf und baut daraus das Plugin in `dist/` |
| `upstream.json` | gepinnter Upstream-Stand: hve-squad-Tag und -Commit, hve-core-Commit |
| `port.json` | Herausgeber und Repo-URL dieses Ports (landen in `plugin.json` und `marketplace.json`) |
| `adapter/host-notes/` | Abschnitt, der an jeden Agenten angehängt wird: übersetzt Copilot-Begriffe (task/runSubagent, Modelle, Memory) nach Claude Code |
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
  aus `apm.yml` des neuen Tags übernehmen), `-PortRevision` bleibt 1.
- **Nur der Port ändert sich:** mit `-PortRevision 2`, `3` usw. bauen.

Dann `CHANGELOG.md` ergänzen, `dist/` und `.claude-plugin/` committen und pushen. Die CI
schlägt fehl, wenn `dist/` nicht zum Build passt. Nutzer holen das Update mit
`/plugin marketplace update hve-squad-claude`.

## Was der Konverter ändert

1. **Agenten-Frontmatter:** `name` in kebab-case (Claude-Code-Pflicht), Copilot-Modell-Pins
   werden zu `sonnet`/`haiku`/`opus`, Copilot-Toolnamen zu Claude-Toolnamen. Die Originalwerte
   bleiben als `squad-name` und `squad-model` erhalten.
2. **Vier Parser-Patches** in `SquadCoordinator.psm1`, `Write-SquadHandoff.ps1` und
   `Resolve-SquadModelRoute.ps1`, damit sie `squad-name`/`squad-model` lesen. Jeder Patch prüft,
   dass seine Stelle genau einmal vorkommt; ändert sich Upstream, bricht der Build ab statt still
   falsch zu bauen.
3. **Host-Hinweise** am Ende jedes Agenten.
4. **Drei Hooks** über den Adapter: `impactful-action-gate` (fragt vor `git push`, Deploy, Merge,
   `rm -rf` usw.), `state-write-guard` (verweigert das Überschreiben von `decisions.md` und
   History-Dateien), `session-start-check`.

## Grenzen dieser Version

- Nur Profil `default`; andere Rollen fehlen und der Coordinator stoppt, statt zu improvisieren.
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

Konvertercode, Adapter und Tests: MIT (`LICENSE`). Das erzeugte Plugin in `dist/` besteht
größtenteils aus Microsoft-Inhalten unter MIT; deren Lizenz- und Hinweisdateien liegen im Plugin.
Details in `NOTICE.md`, Sicherheitsmeldungen nach `SECURITY.md`.
