# HVE Squad für Claude Code (inoffizieller Port, Profil default)

Dieses Plugin bringt den Koordinationsablauf von [HVE Squad](https://github.com/microsoft/hve-squad)
nach Claude Code: Ein Squad Coordinator verteilt eine Anfrage auf Researcher, Lead,
Implementor und Reviewer, hält die Reihenfolge Research → Plan → Implement → Review ein
und schreibt Entscheidungen, History und Verbrauch nach `.copilot-tracking/squad/` ins Repo.

Es ist eine automatische Konvertierung des offiziellen GitHub-Copilot-Plugins und wird
nicht von Microsoft herausgegeben oder unterstützt. Siehe `PORT-NOTICE.md`.

## Voraussetzungen

- Claude Code
- PowerShell 7.4+ (`pwsh`) auf dem PATH

## Installation

Aus dem Marketplace:

```text
/plugin install hve-squad --marketplace {{MARKETPLACE_SOURCE}}
```

Oder lokal ohne Installation: `claude --plugin-dir <repo>/dist/plugins/hve-squad`.

## Start

```bash
claude --agent hve-squad:squad-coordinator
```

Dann `init` senden, die Fragen beantworten (Profil `default`), und danach die Arbeitsanfrage,
z. B. `Füge dem Login-Formular Eingabevalidierung hinzu, mit Tests` oder mit
`mode=autopilot` davor.

## Enthalten

- Agenten: squad-coordinator, squad-researcher, squad-lead, squad-implementor,
  squad-reviewer, squad-scribe, squad-doctor, squad-coach, rpi-researcher, rpi-reviewer,
  rpi-plan-critic
- Skills: squad, rpi, rpi-research, rpi-plan, rpi-plan-critique, rpi-implement,
  rpi-review, rpi-refine, code-review, documentation
- Hooks: Freigabe-Haltepunkt vor `git push`, Deploy, Merge usw.; Schutz der
  append-only-Dateien des Squad-States; Statushinweis beim Sitzungsstart
- `squad-ps`: Hilfsbefehl, der die Squad-PowerShell-Skripte startet

## Nicht enthalten

Andere Profile und Packs, `routing=ranked|economy|manual`, `cost-ceiling`, Federation,
Connectoren, Watch Mode, Squad Studio, exakte Verbrauchsdaten (der Ledger nutzt
Schätzwerte, weil Claude Code keine Copilot-Sitzungsprotokolle schreibt).
