#!/usr/bin/env pwsh
#Requires -Version 7.4
<#
.SYNOPSIS
    Converts the official HVE Squad GitHub Copilot plugin build into a minimal
    Claude Code plugin marketplace (profile "default").
.DESCRIPTION
    1. Fetches microsoft/hve-squad and microsoft/hve-core at the commits pinned in
       upstream.json (or uses checkouts passed in), verifies them, and runs the
       upstream scripts/Build-SquadPlugin.ps1 -Ref <tag>, which reads every file
       from the tagged commit rather than the working tree.
    2. Copies the default-profile cast, the squad skill and the RPI skills into
       the fixed Claude Code plugin layout and rewrites agent frontmatter.
    3. Adds the Claude host adapter: host notes, squad-ps helper, hook adapter.
    The output is the plugin under <OutputRoot>/plugins/hve-squad/ and the
    marketplace file <MarketplaceRoot>/.claude-plugin/marketplace.json, which
    points at the plugin by relative path. MarketplaceRoot defaults to this
    repository's root, so the repository itself can be added with
    /plugin marketplace add <owner>/<repo>.
.EXAMPLE
    ./Build-ClaudePlugin.ps1
    Release build: clones the pinned upstream into .upstream/ and rebuilds dist/.
.EXAMPLE
    ./Build-ClaudePlugin.ps1 -HveSquadRoot ../hve-squad -HveCoreRoot ../hve-core
    Same, with existing clones; they must contain the pinned commits.
.EXAMPLE
    ./Build-ClaudePlugin.ps1 -CopilotBuildRoot ../copilot-build -OutputRoot ../scratch/dist -MarketplaceRoot ../scratch
    Development only: converts an existing upstream build without checking pins.
#>
[CmdletBinding()]
param(
    [string]$HveSquadRoot,
    [string]$HveCoreRoot,
    [string]$CopilotBuildRoot,
    [string]$UpstreamCache = (Join-Path $PSScriptRoot '.upstream'),
    [string]$OutputRoot = (Join-Path $PSScriptRoot 'dist'),
    [string]$MarketplaceRoot = $PSScriptRoot,
    [string]$MarketplaceName = 'hve-squad-claude',
    # Raise for every published rebuild of the same upstream version: Claude Code
    # caches an installed plugin by version and only updates when it changes.
    [ValidateRange(1, 999)][int]$PortRevision = 1
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$adapter = Join-Path $PSScriptRoot 'adapter'

# ---- 1. Upstream Copilot build -------------------------------------------------
$pin = Get-Content (Join-Path $PSScriptRoot 'upstream.json') -Raw | ConvertFrom-Json

function Invoke-Git {
    $out = & git @args 2>&1
    if ($LASTEXITCODE) { throw "git $($args -join ' ') failed: $out" }
    $out
}

function Sync-Upstream([string]$Root, [string]$Url, [string]$Commit, [bool]$MayFetch) {
    if (-not (Test-Path (Join-Path $Root '.git'))) {
        if (-not $MayFetch) { throw "$Root is not a git checkout." }
        Invoke-Git clone --quiet --no-checkout $Url $Root | Out-Null
    }
    & git -C $Root cat-file -e "$Commit^{commit}" 2>$null
    if ($LASTEXITCODE) {
        if (-not $MayFetch) { throw "$Root does not contain the pinned commit $Commit. Run git fetch there." }
        Invoke-Git -C $Root fetch --quiet --tags origin | Out-Null
    }
    (Resolve-Path $Root).Path
}

$pinnedBuild = -not $CopilotBuildRoot
if ($pinnedBuild) {
    $fetch = -not $HveSquadRoot -and -not $HveCoreRoot
    if (-not $fetch -and (-not $HveSquadRoot -or -not $HveCoreRoot)) { throw 'Pass both -HveSquadRoot and -HveCoreRoot, or neither.' }
    if ($fetch) {
        New-Item -ItemType Directory -Force -Path $UpstreamCache | Out-Null
        $HveSquadRoot = Join-Path $UpstreamCache 'hve-squad'
        $HveCoreRoot = Join-Path $UpstreamCache 'hve-core'
    }
    $HveSquadRoot = Sync-Upstream $HveSquadRoot $pin.hveSquad.repository $pin.hveSquad.commit $fetch
    $HveCoreRoot = Sync-Upstream $HveCoreRoot $pin.hveCore.repository $pin.hveCore.commit $fetch

    $tagCommit = (& git -C $HveSquadRoot rev-list -n 1 $pin.hveSquad.tag 2>$null)
    if ($tagCommit -ne $pin.hveSquad.commit) {
        throw "Tag $($pin.hveSquad.tag) in $HveSquadRoot points at '$tagCommit', upstream.json pins $($pin.hveSquad.commit)."
    }
    # Upstream's build script and HVE Core content must both come from the pinned commits.
    # Clones in the cache are switched; checkouts passed in are only checked, never changed.
    foreach ($r in @(@($HveSquadRoot, $pin.hveSquad.commit), @($HveCoreRoot, $pin.hveCore.commit))) {
        if ($fetch) { Invoke-Git -C $r[0] -c advice.detachedHead=false checkout --quiet --force --detach $r[1] | Out-Null }
        $head = (Invoke-Git -C $r[0] rev-parse HEAD)
        if ($head -ne $r[1]) { throw "$($r[0]) is at $head; check out the pinned commit $($r[1]) first (see upstream.json)." }
    }

    $CopilotBuildRoot = Join-Path ([IO.Path]::GetTempPath()) ("hve-squad-copilot-" + [guid]::NewGuid().ToString('n').Substring(0, 8))
    & pwsh -NoProfile -File (Join-Path $HveSquadRoot 'scripts/Build-SquadPlugin.ps1') -RepoRoot $HveSquadRoot `
        -Ref $pin.hveSquad.tag -HveCoreRoot $HveCoreRoot -OutputRoot $CopilotBuildRoot | Out-Host
    if ($LASTEXITCODE) { throw "Upstream Build-SquadPlugin.ps1 failed ($LASTEXITCODE)." }
} else {
    Write-Warning 'Converting an existing upstream build without checking upstream.json pins: development only, do not publish.'
}
$cb = (Resolve-Path $CopilotBuildRoot).Path
$upstream = Get-Content (Join-Path $cb 'plugin.json') -Raw | ConvertFrom-Json
$version = ($upstream.version -replace '\+.*$', '') + "-claude.$PortRevision"

# ---- 2. Output skeleton ----------------------------------------------------------
# Resolve against the PowerShell location; .NET's own current directory can differ.
$full = { param($p) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p).TrimEnd('/', '\') }
$OutputRoot = & $full $OutputRoot
$MarketplaceRoot = & $full $MarketplaceRoot
$sep = [IO.Path]::DirectorySeparatorChar
foreach ($keep in $PSScriptRoot, $MarketplaceRoot) {
    if (((& $full $keep) + $sep).StartsWith($OutputRoot + $sep)) {
        throw "OutputRoot $OutputRoot would delete $keep; choose a dedicated output folder."
    }
}
$pluginSource = [IO.Path]::GetRelativePath($MarketplaceRoot, (Join-Path $OutputRoot 'plugins/hve-squad')) -replace '\\', '/'
if ($pluginSource -match '^\.\.' -or [IO.Path]::IsPathRooted($pluginSource)) {
    throw "OutputRoot must lie inside MarketplaceRoot ($MarketplaceRoot); pass -MarketplaceRoot for a build elsewhere."
}
if (Test-Path $OutputRoot) { Remove-Item $OutputRoot -Recurse -Force }
$plugin = Join-Path $OutputRoot 'plugins/hve-squad'
foreach ($d in '.claude-plugin', 'agents', 'skills', 'hooks/scripts', 'bin') {
    New-Item -ItemType Directory -Force -Path (Join-Path $plugin $d) | Out-Null
}
New-Item -ItemType Directory -Force -Path (Join-Path $MarketplaceRoot '.claude-plugin') | Out-Null

function Write-Utf8([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), [Text.UTF8Encoding]::new($false))
}

# ---- 3. Agents ------------------------------------------------------------------
$agents = [ordered]@{
    'agents/squad/squad-coordinator.agent.md' = 'coordinator'
    'agents/squad/squad-researcher.agent.md'  = 'worker'
    'agents/squad/squad-lead.agent.md'        = 'worker'
    'agents/squad/squad-implementor.agent.md' = 'worker'
    'agents/squad/squad-reviewer.agent.md'    = 'worker'
    'agents/squad/squad-scribe.agent.md'      = 'worker'
    'agents/squad/squad-doctor.agent.md'      = 'worker'
    'agents/squad/squad-coach.agent.md'       = 'worker'
    '.github/plugins/base/agents/hve-core/subagents/rpi-researcher.agent.md'  = 'worker'
    '.github/plugins/base/agents/hve-core/subagents/rpi-reviewer.agent.md'    = 'worker'
    '.github/plugins/base/agents/hve-core/subagents/rpi-plan-critic.agent.md' = 'worker'
}
$toolMap = @{
    'read' = @('Read'); 'search' = @('Grep', 'Glob'); 'edit' = @('Edit', 'Write')
    'execute' = @('Bash'); 'agent' = @('Agent'); 'web' = @('WebFetch', 'WebSearch')
}
$notes = @{
    coordinator = Get-Content (Join-Path $adapter 'host-notes/coordinator.md') -Raw
    worker      = Get-Content (Join-Path $adapter 'host-notes/worker.md') -Raw
}

function ConvertTo-ClaudeAgent([string]$Text, [string]$Stem, [string]$Kind) {
    $Text = $Text.TrimStart([char]0xfeff) -replace "`r`n", "`n"
    $m = [regex]::Match($Text, '\A---\n(?<front>.*?)\n---\n(?<body>.*)\z', 'Singleline')
    if (-not $m.Success) { throw "No frontmatter in $Stem" }
    $fields = [ordered]@{}
    $key = $null
    foreach ($line in $m.Groups['front'].Value -split "`n") {
        $km = [regex]::Match($line, '^(?<k>[A-Za-z][\w-]*):[ \t]*(?<v>.*)$')
        if ($km.Success) { $key = $km.Groups['k'].Value; $fields[$key] = $km.Groups['v'].Value; continue }
        if ($key) { $fields[$key] += "`n" + $line }
    }
    $squadName = $fields['name'].Trim().Trim('"', "'")
    $out = [Collections.Generic.List[string]]::new()
    $out.Add("name: $Stem")
    $out.Add("description: $($fields['description'])")
    $out.Add("squad-name: $squadName")
    if ($fields.Contains('model')) {
        $pin = $fields['model'].Trim().Trim('"', "'")
        $out.Add("squad-model: $pin")
        $alias = [regex]::Match($pin, '^Claude (?<a>Sonnet|Haiku|Opus|Fable)\b')
        if ($alias.Success) { $out.Add("model: $($alias.Groups['a'].Value.ToLowerInvariant())") }
    }
    if ($fields.Contains('tools')) {
        $raw = $fields['tools'] -replace '[\[\]"'']', ''
        $tools = [Collections.Generic.List[string]]::new()
        foreach ($t in ($raw -split '[,\n]' | ForEach-Object { $_.Trim().TrimStart('-').Trim() } | Where-Object { $_ })) {
            if ($toolMap.ContainsKey($t)) { foreach ($c in $toolMap[$t]) { if (-not $tools.Contains($c)) { $tools.Add($c) } } }
        }
        foreach ($c in 'Skill') { if (-not $tools.Contains($c)) { $tools.Add($c) } }
        $out.Add("tools: $($tools -join ', ')")
    }
    if ($fields.Contains('disable-model-invocation')) { $out.Add("disable-model-invocation: $($fields['disable-model-invocation'].Trim())") }
    return "---`n" + ($out -join "`n") + "`n---`n" + $m.Groups['body'].Value.TrimEnd() + "`n" + $notes[$Kind]
}

foreach ($rel in $agents.Keys) {
    $src = Join-Path $cb $rel
    if (-not (Test-Path $src)) { throw "Upstream agent missing: $rel" }
    $stem = [IO.Path]::GetFileName($rel) -replace '\.agent\.md$', ''
    $text = ConvertTo-ClaudeAgent (Get-Content $src -Raw) $stem $agents[$rel]
    Write-Utf8 (Join-Path $plugin "agents/$stem.agent.md") $text
}

# ---- 4. Skills ------------------------------------------------------------------
Copy-Item (Join-Path $cb 'skills/squad') (Join-Path $plugin 'skills/squad') -Recurse
Remove-Item (Join-Path $plugin 'skills/squad/extensions') -Recurse -Force -ErrorAction SilentlyContinue
$hveSkills = @(
    '.github/plugins/base/skills/rpi/rpi'
    '.github/plugins/base/skills/rpi/rpi-research'
    '.github/plugins/base/skills/rpi/rpi-plan'
    '.github/plugins/base/skills/rpi/rpi-plan-critique'
    '.github/plugins/base/skills/rpi/rpi-implement'
    '.github/plugins/base/skills/rpi/rpi-review'
    '.github/plugins/base/skills/rpi/rpi-refine'
    '.github/plugins/base/skills/coding-standards/code-review'
    '.github/plugins/sdlc/skills/hve-core/documentation'
)
foreach ($rel in $hveSkills) {
    $src = Join-Path $cb $rel
    if (-not (Test-Path (Join-Path $src 'SKILL.md'))) { throw "Upstream skill missing: $rel" }
    Copy-Item $src (Join-Path $plugin ('skills/' + (Split-Path $rel -Leaf))) -Recurse
}

# Squad scripts identify agents by their Copilot display name and read the
# Copilot model pin from frontmatter. Claude Code requires a kebab-case `name`
# and a Claude model alias, so the converter keeps the originals in
# `squad-name` / `squad-model` and these patches make the parsers prefer them.
function Edit-Exact([string]$Rel, [string]$Old, [string]$New) {
    $path = Join-Path $plugin "skills/squad/scripts/$Rel"
    $text = [IO.File]::ReadAllText($path)
    $count = ([regex]::Matches($text, [regex]::Escape($Old))).Count
    if ($count -ne 1) { throw "Patch for $Rel expected 1 match, found $count; upstream changed." }
    Write-Utf8 $path $text.Replace($Old, $New)
}
$loopName = @'
$lines[$i] -match '^name:\s*(.+?)\s*$') { $name = $Matches[1].Trim('"', "'") }
'@.Trim()
$loopNameNew = @'
$lines[$i] -match '^(squad-)?name:\s*(.+?)\s*$') { if ($Matches[1] -or -not $name) { $name = $Matches[2].Trim('"', "'") } }
'@.Trim()
Edit-Exact 'SquadCoordinator.psm1' `
    '$name = [regex]::Match($front, ''(?m)^name:[ \t]*(?<value>[^\n]+)$'')' `
    '$name = [regex]::Match($front, ''(?m)^squad-name:[ \t]*(?<value>[^\n]+)$''); if (-not $name.Success) { $name = [regex]::Match($front, ''(?m)^name:[ \t]*(?<value>[^\n]+)$'') }'
Edit-Exact 'SquadCoordinator.psm1' `
    '$pin = [regex]::Match($front, ''(?m)^model:[ \t]*(?<value>[^\n]+)$'')' `
    '$pin = [regex]::Match($front, ''(?m)^squad-model:[ \t]*(?<value>[^\n]+)$''); if (-not $pin.Success) { $pin = [regex]::Match($front, ''(?m)^model:[ \t]*(?<value>[^\n]+)$'') }'
Edit-Exact 'Write-SquadHandoff.ps1' $loopName $loopNameNew
Edit-Exact 'Write-SquadHandoff.ps1' `
    '$lines[$i] -match ''^model:\s*(.+?)\s*$'') { $modelText = $Matches[1] }' `
    '$lines[$i] -match ''^(squad-)?model:\s*(.+?)\s*$'') { if ($Matches[1] -or -not $modelText) { $modelText = $Matches[2] } }'
Edit-Exact 'Resolve-SquadModelRoute.ps1' $loopName $loopNameNew
Edit-Exact 'Resolve-SquadModelRoute.ps1' `
    '$lines[$i] -match ''^model:\s*(.+?)\s*$'') { $model = (($Matches[1]' `
    '$lines[$i] -match ''^(squad-)?model:\s*(.+?)\s*$'') { if ($Matches[1] -or -not $model) { $model = (($Matches[2]'
Edit-Exact 'Resolve-SquadModelRoute.ps1' `
    "-replace '\s*\((?:copilot|github|anthropic|openai)\)\s*$', '').Trim() }`n        }`n        if (`$name -ceq `$AgentName) { return `$model }" `
    "-replace '\s*\((?:copilot|github|anthropic|openai)\)\s*$', '').Trim() } }`n        }`n        if (`$name -ceq `$AgentName) { return `$model }"

# ---- 5. Hooks and helper --------------------------------------------------------
foreach ($s in 'session-start-check', 'impactful-action-gate', 'state-write-guard') {
    Copy-Item (Join-Path $cb "hooks/scripts/$s.sh") (Join-Path $plugin 'hooks/scripts')
}
Copy-Item (Join-Path $adapter 'hooks/claude-adapter.sh') (Join-Path $plugin 'hooks')
Copy-Item (Join-Path $adapter 'bin/squad-ps') (Join-Path $plugin 'bin')
$hook = { param($ev, $stem) [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/claude-adapter.sh`" $ev $stem"; timeout = 10 } }
$hooks = [ordered]@{
    hooks = [ordered]@{
        SessionStart = @([ordered]@{ hooks = @(& $hook 'SessionStart' 'session-start-check') })
        PreToolUse   = @(
            [ordered]@{ matcher = 'Bash|PowerShell'; hooks = @(& $hook 'PreToolUse' 'impactful-action-gate') }
            [ordered]@{ matcher = 'Write|Edit'; hooks = @(& $hook 'PreToolUse' 'state-write-guard') }
        )
    }
}
Write-Utf8 (Join-Path $plugin 'hooks/hooks.json') (($hooks | ConvertTo-Json -Depth 10) + "`n")

# ---- 6. Manifests, licences, readme ---------------------------------------------
# Publisher of this port (port.json), not Microsoft: issues about the port belong here.
$port = Get-Content (Join-Path $PSScriptRoot 'port.json') -Raw | ConvertFrom-Json
$publisher = if ($port.publisher) { "$($port.publisher)" } else { 'Unofficial HVE Squad port' }
if (-not $port.repository) {
    Write-Warning 'port.json has no repository: homepage falls back to upstream. Fill it in before publishing.'
}
$manifest = [ordered]@{
    name        = 'hve-squad'
    version     = $version
    description = 'Unofficial Claude Code port of HVE Squad (microsoft/hve-squad), default profile only: a coordinator with researcher, lead, implementor, reviewer and scribe, gated Research-Plan-Implement-Review, and squad state under .copilot-tracking/squad/.'
    author      = [ordered]@{ name = $publisher }
    homepage    = if ($port.repository) { "$($port.repository)" } else { 'https://github.com/microsoft/hve-squad' }
    license     = 'MIT'
    keywords    = @('hve', 'hve-squad', 'multi-agent', 'rpi')
}
if ($port.repository) { $manifest['repository'] = "$($port.repository)" }
Write-Utf8 (Join-Path $plugin '.claude-plugin/plugin.json') (($manifest | ConvertTo-Json -Depth 5) + "`n")
$market = [ordered]@{
    name    = $MarketplaceName
    owner   = [ordered]@{ name = $publisher }
    description = 'Unofficial Claude Code conversion of HVE Squad (microsoft/hve-squad), default profile.'
    plugins = @([ordered]@{
            name        = 'hve-squad'
            source      = "./$pluginSource"
            description = $manifest.description
            version     = $version
        })
}
Write-Utf8 (Join-Path $MarketplaceRoot '.claude-plugin/marketplace.json') (($market | ConvertTo-Json -Depth 5) + "`n")
$marketSource = if ("$($port.repository)" -match '^https://github\.com/([^/]+/[^/]+?)(\.git)?/?$') { $Matches[1] } else { '<owner>/<repo>' }
Write-Utf8 (Join-Path $plugin 'README.md') ((Get-Content (Join-Path $adapter 'plugin-README.md') -Raw).Replace('{{MARKETPLACE_SOURCE}}', $marketSource))
foreach ($f in 'LICENSE.TXT', 'NOTICE', 'third-party') {
    if (Test-Path (Join-Path $cb $f)) { Copy-Item (Join-Path $cb $f) $plugin -Recurse }
}
$provenance = if ($pinnedBuild) {
    "Built from microsoft/hve-squad $($pin.hveSquad.tag) (commit $($pin.hveSquad.commit))`nand microsoft/hve-core commit $($pin.hveCore.commit)."
} else { 'Development build from an unpinned upstream build: not for publication.' }
Write-Utf8 (Join-Path $plugin 'PORT-NOTICE.md') @"
# Unofficial port

This plugin is an unofficial, automated conversion of HVE Squad $($upstream.version)
(https://github.com/microsoft/hve-squad, MIT) and its pinned HVE Core content
(https://github.com/microsoft/hve-core, MIT) for Claude Code. It is not published,
endorsed or supported by Microsoft. Upstream licences and notices are kept in
LICENSE.TXT, NOTICE and third-party/. NOTICE also describes HVE Core skills derived
from OWASP publications (CC BY-SA 4.0); none of those skills is part of this port,
which ships only MIT-licensed content.

Changes made by the conversion: agent frontmatter rewritten for Claude Code
(kebab-case names, model aliases, tool names) with the original values kept in
squad-name and squad-model; a "Claude Code Host Adapter" section appended to each
agent; SquadCoordinator.psm1, Write-SquadHandoff.ps1 and Resolve-SquadModelRoute.ps1
read squad-name/squad-model; three hook scripts are
wrapped by hooks/claude-adapter.sh; bin/squad-ps added. Only the default-profile
cast is included.

$provenance
"@

if ($pinnedBuild) { Remove-Item $cb -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host "Claude plugin written to $plugin (version $version)"
Write-Host "Marketplace file: $(Join-Path $MarketplaceRoot '.claude-plugin/marketplace.json') (source ./$pluginSource)"
Write-Host ("Agents: {0}  Skills: {1}" -f (Get-ChildItem (Join-Path $plugin 'agents')).Count, (Get-ChildItem (Join-Path $plugin 'skills') -Directory).Count)
