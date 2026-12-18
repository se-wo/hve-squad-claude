#!/usr/bin/env pwsh
# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.6

<#
.SYNOPSIS
    Installs a registered external squad agent for Claude Code.
.DESCRIPTION
    Upstream installs external agents with `apm install <source> --target copilot`.
    APM can target Claude Code, but it copies the agent unchanged, so Copilot tool
    names, Copilot model names and display names with spaces remain, and Claude
    Code refuses to start an agent whose tools list names no Claude Code tool.

    This script accepts only a source that the roster catalog registers as an
    external agent, downloads that file at its pinned commit, converts the
    frontmatter to Claude Code and writes .claude/agents/<stem>.agent.md in the
    repository. The original display name and model stay in `squad-name` and
    `squad-model`, which the squad scripts read. Claude Code loads new agents at
    session start, so the agent is available after a restart.
.PARAMETER Source
    The registered source, for example
    github/awesome-copilot/agents/qa-subagent.agent.md#<40-character commit>.
.PARAMETER ContentPath
    Test only: read the agent from this file instead of downloading it.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)][string]$Source,
    [string]$RepoRoot = (Get-Location).ProviderPath,
    [switch]$Confirmed,
    [string]$ContentPath
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'SquadCoordinator.psm1') -Force

function ConvertTo-ClaudeTools([string[]]$Tools) {
    $map = [ordered]@{
        '^(codebase|search/codebase)$'                       = @('Read', 'Grep', 'Glob')
        '^(search|search/.+)$'                               = @('Grep', 'Glob')
        '^(read|read/readFile)$'                             = @('Read')
        '^(edit|edit/.+)$'                                   = @('Edit', 'Write')
        '^(execute|execute/.+|runCommands|runInTerminal|runTasks|runTests)$' = @('Bash')
        '^(web|web/.+|fetch)$'                               = @('WebFetch', 'WebSearch')
        '^(agent|agent/.+|runSubagent)$'                     = @('Agent')
        '^(todo|todos)$'                                     = @('TodoWrite')
        '^(ask_user|vscode/askQuestions)$'                   = @('AskUserQuestion')
    }
    $out = [Collections.Generic.List[string]]::new()
    $dropped = [Collections.Generic.List[string]]::new()
    foreach ($t in $Tools) {
        $hit = $null
        foreach ($k in $map.Keys) { if ($t -cmatch $k) { $hit = $map[$k]; break } }
        if (-not $hit -and $t -cmatch '^(?<srv>[A-Za-z0-9-]+)/(?<tool>[A-Za-z0-9_-]+)$' -and
            $Matches.srv -cnotin @('read', 'execute', 'vscode', 'search', 'edit', 'web', 'agent')) {
            $hit = @("mcp__$($Matches.srv)__$($Matches.tool)")
        }
        if (-not $hit) { $dropped.Add($t); continue }
        foreach ($c in $hit) { if (-not $out.Contains($c)) { $out.Add($c) } }
    }
    [pscustomobject]@{ Tools = $out.ToArray(); Dropped = $dropped.ToArray() }
}

$receipt = [ordered]@{ schemaVersion = 1; status = 'FAIL'; source = $Source }
try {
    if (-not $Confirmed) { throw 'External agent installation requires explicit confirmation (-Confirmed).' }
    $m = [regex]::Match($Source, '^(?<owner>[A-Za-z0-9_.-]+)/(?<repo>[A-Za-z0-9_.-]+)/(?<path>(?:[A-Za-z0-9_.-]+/)*(?<stem>[a-z0-9]+(?:-[a-z0-9]+)*)\.agent\.md)#(?<sha>[0-9a-f]{40})$')
    if (-not $m.Success) { throw "Source must be <owner>/<repo>/<path>/<name>.agent.md#<40-character commit>: $Source" }

    # Only sources the roster catalog registers as external agents.
    $catalog = Join-Path (Split-Path -Parent $PSScriptRoot) 'references/roster-catalog.md'
    $tables = @(Read-SquadTables $catalog | Where-Object { 'Install or Entry' -in $_.Header -and 'Resource Kind' -in $_.Header })
    $registered = @($tables | ForEach-Object { $_.Rows } | Where-Object {
            ([string]$_['Resource Kind']).Trim() -ceq 'agent' -and
            ([string]$_['Install or Entry']) -match "Install-SquadClaudeAgent\.ps1 $([regex]::Escape($Source))(?=``|\s|$)"
        })
    if (-not $registered.Count) { throw "Source is not a registered external agent: $Source" }

    $RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath
    $agentsDir = Join-Path $RepoRoot '.claude/agents'
    $dest = Join-Path $agentsDir "$($m.Groups['stem'].Value).agent.md"
    if ((Test-Path -LiteralPath $dest) -and -not ((Get-Content -LiteralPath $dest -Raw) -match '(?m)^squad-external-source:')) {
        throw "$dest exists and was not written by this installer; leaving it unchanged."
    }

    $text = if ($ContentPath) { Get-Content -LiteralPath $ContentPath -Raw }
    else {
        $url = "https://raw.githubusercontent.com/$($m.Groups['owner'].Value)/$($m.Groups['repo'].Value)/$($m.Groups['sha'].Value)/$($m.Groups['path'].Value)"
        (Invoke-WebRequest -Uri $url -UseBasicParsing).Content
    }
    $text = $text.TrimStart([char]0xfeff) -replace "`r`n", "`n"
    $fm = [regex]::Match($text, '\A---\n(?<front>.*?)\n---\n(?<body>.*)\z', 'Singleline')
    if (-not $fm.Success) { throw 'The agent file has no frontmatter.' }
    $fields = [ordered]@{}; $key = $null
    foreach ($line in $fm.Groups['front'].Value -split "`n") {
        $km = [regex]::Match($line, '^(?<k>[A-Za-z][\w-]*):[ \t]*(?<v>.*)$')
        if ($km.Success) { $key = $km.Groups['k'].Value; $fields[$key] = $km.Groups['v'].Value; continue }
        if ($key) { $fields[$key] += "`n" + $line }
    }
    $unquote = { param($v) $v.Trim().Trim('"', "'") }
    $stem = $m.Groups['stem'].Value
    $squadName = if ($fields.Contains('name')) { & $unquote $fields['name'] } else { $stem }

    $out = [Collections.Generic.List[string]]::new()
    $out.Add("name: $stem")
    if ($fields.Contains('description')) { $out.Add("description: $($fields['description'])") }
    $out.Add("squad-name: $squadName")
    $model = ''
    if ($fields.Contains('model')) {
        $pin = & $unquote $fields['model']
        $out.Add("squad-model: $pin")
        $alias = [regex]::Match($pin, '(?i)^claude[ -](?<a>sonnet|haiku|opus|fable)\b')
        if ($alias.Success) { $model = $alias.Groups['a'].Value.ToLowerInvariant(); $out.Add("model: $model") }
    }
    $conv = $null
    if ($fields.Contains('tools')) {
        $list = @(($fields['tools'] -replace '[\[\]"'']', '') -split '[,\n]' | ForEach-Object { $_.Trim().TrimStart('-').Trim() } | Where-Object { $_ })
        $conv = ConvertTo-ClaudeTools $list
        # Copilot grants nothing for a list of unknown tools; keep the agent able to read.
        $tools = if ($conv.Tools.Count) { $conv.Tools } else { @('Read', 'Grep', 'Glob') }
        $out.Add("tools: $($tools -join ', ')")
    }
    if ($fields.Contains('disable-model-invocation')) { $out.Add("disable-model-invocation: $($fields['disable-model-invocation'].Trim())") }
    $out.Add("squad-external-source: $Source")

    $note = @"


## Claude Code Host

Installed for Claude Code by the HVE Squad port from ``$Source``. Copilot tool
names in this file map to Claude Code tools: terminal and tasks to Bash, file
edits to Edit and Write, codebase and file search to Read, Grep and Glob, and
fetch to WebFetch.
"@
    New-Item -ItemType Directory -Force -Path $agentsDir | Out-Null
    [IO.File]::WriteAllText($dest, "---`n" + ($out -join "`n") + "`n---`n" + $fm.Groups['body'].Value.TrimEnd() + $note + "`n", [Text.UTF8Encoding]::new($false))

    $receipt.status = 'PASS'
    $receipt.path = [IO.Path]::GetRelativePath($RepoRoot, $dest) -replace '\\', '/'
    $receipt.agentType = $stem
    $receipt.squadName = $squadName
    $receipt.model = $model
    $receipt.tools = if ($conv) { , @($conv.Tools) } else { 'inherited' }
    $receipt.droppedTools = @(if ($conv) { $conv.Dropped })
    $receipt.restartRequired = $true
    $receipt | ConvertTo-Json -Depth 5 -Compress
    exit 0
}
catch {
    $receipt.error = $_.Exception.Message
    $receipt | ConvertTo-Json -Depth 5 -Compress
    exit 1
}
