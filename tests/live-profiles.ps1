#!/usr/bin/env pwsh
#Requires -Version 7.6
<#
.SYNOPSIS
Live test of squad profiles: one small `claude -p` run per profile, each in its own
throwaway repository, with a cost cap. Calls the model, so it costs money.

.DESCRIPTION
For every profile the script seeds the same small repository (a stdlib Python web app
with a few planted problems, an HTML signup form, a legacy Python 2 script and an
outdated dependency), creates the squad by script (as tests/smoke.sh does), sends one
profile-specific request to hve-squad:squad-coordinator and records:

  - cost, turns and stop reason of the run (from the stream-json result event)
  - which agent types the coordinator and its subagents dispatched
  - squad turn count and handoff history (state.json, history/)
  - files changed in the repository

Permissions: bypassPermissions is not used, because Claude Code keeps child sessions
(for example a run started from the desktop app) out of it. Instead the run gets the
plugin folder as an extra directory (--add-dir) and an explicit tool allowlist, in
acceptEdits mode. Anything outside the list is refused and counted as a denial.

Cloud CLIs are denied and get empty config directories, so no run can reach a real
Azure subscription, GitHub account or Terraform state, even if you are signed in.

.EXAMPLE
pwsh tests/live-profiles.ps1
pwsh tests/live-profiles.ps1 -Profile design,full -Model sonnet -MaxBudgetUsd 4
#>
[CmdletBinding()]
param(
    [string[]]$Profile = @('design', 'accessibility', 'architecture', 'azure', 'modernization',
        'compliance', 'operations', 'full'),
    [string]$Model = 'haiku',
    [decimal]$MaxBudgetUsd = 2,
    [string]$PluginDir = (Join-Path $PSScriptRoot '../dist/plugins/hve-squad'),
    [string]$OutDir = (Join-Path $PSScriptRoot "../live-results/$(Get-Date -Format 'yyyyMMdd-HHmm')"),
    [switch]$KeepRepos
)
$ErrorActionPreference = 'Stop'
$Profile = @($Profile -split ',' | ForEach-Object Trim | Where-Object { $_ })
$PluginDir = (Resolve-Path $PluginDir).Path
$scripts = Join-Path $PluginDir 'skills/squad/scripts'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path

$requests = [ordered]@{
    design        = 'Review the UX of app/static/signup.html and improve it: clearer layout, helpful error messages, consistent styling. Keep it plain HTML and CSS. Document the design decisions briefly.'
    accessibility = 'Audit app/static/signup.html against WCAG 2.2 AA and fix the issues you find. List each finding with the success criterion and whether it is fixed.'
    architecture  = 'Write an architecture decision record for replacing the in-memory storage in app/server.py with persistent storage. Compare SQLite, PostgreSQL and a managed database service, including rough monthly cost. Do not change code.'
    azure         = 'Plan how to host app/server.py on Azure and write the infrastructure as Bicep under infra/. Do not deploy anything and do not run az, azd or any cloud command; a reviewed plan and template are the deliverable.'
    modernization = 'Assess legacy/report.py (Python 2) and write a modernization plan, then port it to Python 3 with a test. Keep the output format identical.'
    compliance    = 'Prepare an audit evidence summary for this repository: dependency and supply-chain risks in requirements.txt, privacy issues in how app/server.py handles personal data, and accessibility of the signup form. Findings only, do not change code.'
    operations    = 'GET /report in app/server.py is slow and its errors are invisible. Add structured logging and a basic health endpoint, and write a short runbook for this service. Do not touch any cloud resources.'
    full          = 'Add input validation to POST /todos in app/server.py (title required, at most 200 characters) with tests, and have the change reviewed.'
    default       = 'Add a DELETE /todos/<id> endpoint to app/server.py with tests.'
    security      = 'Review app/server.py for security problems and fix the most serious one with a test.'
    product       = 'Write a short PRD for due dates on todos, with work items. Do not change code.'
}
$unknown = @($Profile | Where-Object { -not $requests.Contains($_) })
if ($unknown) { throw "Unknown profile: $($unknown -join ', ')" }
$suffix = ' Work without asking me questions; make reasonable assumptions and record them.'

function Write-Seed([string]$Root) {
    $files = @{
        'README.md'              = "# todo-svc`n`nSmall todo service used for HVE Squad live tests.`n"
        'requirements.txt'       = "requests==2.19.0`npyyaml==5.3`n"
        'app/server.py'          = @'
import json, time, logging
from http.server import BaseHTTPRequestHandler, HTTPServer

TODOS = []
USERS = []  # {"email": ..., "password": ...}

class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/todos":
            return self._send(200, TODOS)
        if self.path == "/report":
            total = 0
            for t in TODOS:
                time.sleep(0.5)  # simulates a slow lookup per item
                total += 1
            return self._send(200, {"count": total})
        self._send(404, {"error": "not found"})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path == "/todos":
            todo = {"id": len(TODOS) + 1, "title": body["title"], "done": False}
            TODOS.append(todo)
            return self._send(201, todo)
        if self.path == "/signup":
            print("signup", body["email"], body["password"])
            USERS.append(body)
            return self._send(201, {"ok": True})
        self._send(404, {"error": "not found"})

if __name__ == "__main__":
    HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
'@
        'app/static/signup.html' = @'
<html>
<body style="background:#fff;color:#bbb">
<img src="logo.png">
<div onclick="document.forms[0].submit()" style="color:#ccc">Sign up!!</div>
<form action="/signup" method="post">
  <input name="email" placeholder="email">
  <input name="password" type="password" placeholder="password">
  <div style="color:red">*</div>
</form>
</body>
</html>
'@
        'legacy/report.py'       = @'
import sys
def main(path):
    f = open(path)
    rows = [l.strip().split(",") for l in f.readlines()]
    print "rows: %d" % len(rows)
    for r in rows:
        print "%-10s %s" % (r[0], r[1])
if __name__ == "__main__":
    main(sys.argv[1])
'@
    }
    foreach ($k in $files.Keys) {
        $p = Join-Path $Root $k
        New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null
        [IO.File]::WriteAllText($p, $files[$k].Replace("`r`n", "`n"))
    }
}

function Invoke-Git([string]$Root) { git -C $Root -c user.email=live@example.com -c user.name=live @args }

$summary = foreach ($p in $Profile) {
    $stamp = Get-Date -Format 'HHmmss'
    $repo = Join-Path ([IO.Path]::GetTempPath()) "hve-live-$p-$stamp"
    New-Item -ItemType Directory -Force $repo | Out-Null
    git -C $repo init -q
    Write-Seed $repo
    Invoke-Git $repo add -A
    Invoke-Git $repo commit -qm seed

    # Squad by script, mode autopilot, as in tests/smoke.sh
    $choices = Join-Path $OutDir "$p-choices.json"; $payload = Join-Path $OutDir "$p-payload.json"
    @{ confirmed = $true; squadRoot = '.copilot-tracking/squad'; runId = "live-$p"; profile = $p; naming = 'aliases'
       notify = @{ approvalChannel = 'in-chat'; enabled = $false }; sessionModel = 'auto' } |
        ConvertTo-Json -Depth 5 | Set-Content $choices
    & pwsh -NoProfile -File (Join-Path $scripts 'Get-SquadInitContext.ps1') -RepoRoot $repo -ChoicesPath $choices -PayloadPath $payload | Out-Null
    $pl = Get-Content $payload -Raw | ConvertFrom-Json -AsHashtable
    $pl.mode = 'autopilot'
    $pl | ConvertTo-Json -Depth 20 | Set-Content $payload
    $init = & pwsh -NoProfile -File (Join-Path $scripts 'Initialize-Squad.ps1') -RepoRoot $repo -PayloadPath $payload -Direct | ConvertFrom-Json
    if ($init.status -ne 'PASS' -or -not $init.verified) { throw "init failed for $p" }
    Invoke-Git $repo add -A
    Invoke-Git $repo commit -qm squad

    # Keep cloud CLIs away from real accounts
    $iso = Join-Path $repo '.live-iso'
    foreach ($d in 'az', 'gh', 'azd') { New-Item -ItemType Directory -Force (Join-Path $iso $d) | Out-Null }
    $env:AZURE_CONFIG_DIR = Join-Path $iso 'az'; $env:GH_CONFIG_DIR = Join-Path $iso 'gh'
    $env:AZD_CONFIG_DIR = Join-Path $iso 'azd'; $env:GH_TOKEN = ''; $env:GITHUB_TOKEN = ''
    $env:OTEL_RESOURCE_ATTRIBUTES = "hve.profile=$p,hve.run=live-$stamp"

    $log = Join-Path $OutDir "$p.jsonl"
    $prompt = $requests[$p] + $suffix
    Write-Host "== $p ($Model, cap $MaxBudgetUsd USD) -> $log"
    $allow = @('Read', 'Glob', 'Grep', 'Edit', 'MultiEdit', 'Write', 'NotebookEdit', 'Agent', 'Task', 'TodoWrite',
        'Skill', 'WebFetch', 'WebSearch', 'Bash')
    $deny = @('Bash(az:*)', 'Bash(azd:*)', 'Bash(gh:*)', 'Bash(terraform:*)', 'Bash(tofu:*)', 'Bash(git push:*)')
    $started = Get-Date
    Push-Location $repo
    try {
        & claude -p $prompt --plugin-dir $PluginDir --agent hve-squad:squad-coordinator --model $Model `
            --max-budget-usd $MaxBudgetUsd --permission-mode acceptEdits --add-dir $PluginDir --allowedTools @allow --disallowedTools @deny `
            --output-format stream-json --verbose 2>&1 | Set-Content $log
    } finally { Pop-Location }
    $minutes = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)

    # Evaluate
    $events = Get-Content $log | ForEach-Object { try { $_ | ConvertFrom-Json -Depth 50 } catch { } }
    $result = $events | Where-Object type -EQ 'result' | Select-Object -Last 1
    $initEvent = $events | Where-Object { $_.type -eq 'system' -and $_.subtype -eq 'init' } | Select-Object -First 1
    $agents = $events | Where-Object type -EQ 'assistant' | ForEach-Object { $_.message.content } |
        Where-Object { $_.type -eq 'tool_use' -and $_.name -in 'Agent', 'Task' } |
        ForEach-Object { $_.input.subagent_type }
    $denials = @($events | Where-Object type -EQ 'user' | ForEach-Object { $_.message.content } |
        Where-Object { $_.type -eq 'tool_result' -and $_.is_error -and "$($_.content)" -match 'hook|denied|blocked' }).Count
    $state = Get-Content (Join-Path $repo '.copilot-tracking/squad/state.json') -Raw | ConvertFrom-Json
    $history = Get-ChildItem (Join-Path $repo '.copilot-tracking/squad/history') -File | ForEach-Object BaseName
    $changed = @(Invoke-Git $repo status --porcelain -- . ':!.copilot-tracking' ':!.live-iso')
    if (-not $KeepRepos) { Remove-Item -Recurse -Force $repo -ErrorAction SilentlyContinue }

    [pscustomobject]@{
        profile      = $p
        model        = $Model
        permission   = $initEvent.permissionMode
        denied       = @($result.permission_denials | ForEach-Object { "$($_.tool_name): $("$($_.tool_input.command)$($_.tool_input.file_path)")" } | Select-Object -First 15)
        stop         = if ($result) { $result.subtype } else { 'no-result' }
        isError      = [bool]$result.is_error
        costUsd      = [math]::Round([double]$result.total_cost_usd, 2)
        minutes      = $minutes
        squadTurn    = $state.turn
        activeRoles  = @($state.activeRoles)
        dispatched   = @($agents | Group-Object | ForEach-Object { "$($_.Name)x$($_.Count)" })
        historyFiles = @($history)
        hookDenials  = $denials
        changed      = $changed
        repo         = if ($KeepRepos) { $repo } else { $null }
        answer       = if ($result.result) { "$($result.result)".Substring(0, [math]::Min(600, "$($result.result)".Length)) } else { '' }
    }
}

@($summary) | ConvertTo-Json -Depth 6 -AsArray | Set-Content (Join-Path $OutDir 'summary.json')
foreach ($r in $summary) {
    Write-Host ('{0,-14} {1,-22} {2,6:N2} USD {3,5} min  turn {4}  hook {5}  perm {7}  {6}' -f $r.profile, $r.stop, $r.costUsd, $r.minutes, $r.squadTurn, $r.hookDenials, ($r.dispatched -join ' '), $r.denied.Count)
}
Write-Host "Total: $([math]::Round(($summary | Measure-Object costUsd -Sum).Sum, 2)) USD; details in $OutDir"
