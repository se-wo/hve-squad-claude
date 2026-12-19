#!/usr/bin/env pwsh
#Requires -Version 7.6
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
    # Overrides "revision" in port.json. Raise it for every published rebuild of the
    # same upstream version: Claude Code caches a plugin by version.
    [ValidateRange(0, 999)][int]$PortRevision = 0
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
$port = Get-Content (Join-Path $PSScriptRoot 'port.json') -Raw | ConvertFrom-Json
if (-not $PortRevision) { $PortRevision = if ($port.PSObject.Properties['revision'] -and $port.revision) { [int]$port.revision } else { 1 } }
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

# ---- 3. Inventory -----------------------------------------------------------------
function Split-Frontmatter([string]$Text, [string]$What) {
    $Text = $Text.TrimStart([char]0xfeff) -replace "`r`n", "`n"
    $m = [regex]::Match($Text, '\A---\n(?<front>.*?)\n---\n(?<body>.*)\z', 'Singleline')
    if (-not $m.Success) { throw "No frontmatter in $What" }
    $fields = [ordered]@{}
    $key = $null
    foreach ($line in $m.Groups['front'].Value -split "`n") {
        $km = [regex]::Match($line, '^(?<k>[A-Za-z][\w-]*):[ \t]*(?<v>.*)$')
        if ($km.Success) { $key = $km.Groups['k'].Value; $fields[$key] = $km.Groups['v'].Value; continue }
        if ($key) { $fields[$key] += "`n" + $line }
    }
    [pscustomobject]@{ Fields = $fields; Body = $m.Groups['body'].Value }
}
function Get-ListValue([string]$Raw) {
    @(($Raw -replace '[\[\]"'']', '') -split '[,\n]' | ForEach-Object { $_.Trim().TrimStart('-').Trim() } | Where-Object { $_ })
}
function ConvertTo-Kebab([string]$Name) { ($Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-') }
function Get-SkillLicense([string]$Dir) {
    $l = (Split-Frontmatter (Get-Content (Join-Path $Dir 'SKILL.md') -Raw) $Dir).Fields['license']
    if ($l) { $l.Trim().Trim('"', "'") } else { 'MIT' }   # no field: HVE Core's repository licence
}

# Agents: everything the upstream plugin ships, keyed by file stem.
$agentFiles = [Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
foreach ($rel in @(@($upstream.agents) + 'agents')) {
    $p = Join-Path $cb $rel
    if (-not (Test-Path $p)) { throw "Upstream agent missing: $rel" }
    $files = if (Test-Path $p -PathType Container) { @(Get-ChildItem $p -Recurse -File -Filter '*.agent.md') } else { @(Get-Item $p) }
    foreach ($f in $files) {
        $stem = $f.Name -replace '\.agent\.md$', ''
        if ($stem -cnotmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw "Agent file stem is not kebab-case: $($f.FullName)" }
        if ($agentFiles.ContainsKey($stem) -and $agentFiles[$stem] -ne $f.FullName) { throw "Two upstream agents share the stem $stem." }
        $agentFiles[$stem] = $f.FullName
    }
}
$agentDocs = @{}; $typeByName = @{}
foreach ($stem in $agentFiles.Keys) {
    $doc = Split-Frontmatter (Get-Content $agentFiles[$stem] -Raw) $stem
    $agentDocs[$stem] = $doc
    $typeByName[$doc.Fields['name'].Trim().Trim('"', "'")] = $stem
}

# Skills: the squad skill plus every upstream skill, flattened to skills/<name>.
$skillDirs = [ordered]@{}
foreach ($rel in @($upstream.skills)) {
    $d = Join-Path $cb $rel.TrimEnd('/')
    if (-not (Test-Path (Join-Path $d 'SKILL.md'))) { throw "Upstream skill missing: $rel" }
    $name = Split-Path $d -Leaf
    if ($skillDirs.Contains($name)) { throw "Two upstream skills share the name $name." }
    $skillDirs[$name] = $d
}
if (-not $skillDirs.Contains('squad')) { $skillDirs['squad'] = Join-Path $cb 'skills/squad' }
if ($skillDirs.Contains('hve-rules')) { throw 'An upstream skill is called hve-rules; rename the rules skill.' }
$skillLicense = [ordered]@{}
foreach ($n in $skillDirs.Keys) { $skillLicense[$n] = Get-SkillLicense $skillDirs[$n] }

# Rules (Copilot instructions with applyTo globs) become the hve-rules skill.
$rules = [Collections.Generic.SortedDictionary[string, string]]::new([StringComparer]::Ordinal)
foreach ($rel in @($upstream.rules)) {
    $f = Join-Path $cb $rel
    $base = (Split-Path $f -Leaf) -replace '\.instructions\.md$', '' -replace '\.md$', ''
    if ($rules.ContainsKey($base)) { throw "Two upstream rules share the name $base." }
    $rules[$base] = $f
}
$squadRules = @{}
Get-ChildItem (Join-Path $cb 'skills/squad/references/rules') -File -Filter '*.md' | ForEach-Object { $squadRules[$_.BaseName] = $true }

# ---- 4. Path rewriting ------------------------------------------------------------
# Upstream documents point at HVE Core source paths (.github/skills/<group>/<name>/...,
# .github/agents/..., .github/instructions/...). Map those that this plugin ships to
# their place in the plugin; anything else (the user's repository, packs) stays.
$refPattern = '\.github/(?:plugins/[a-z0-9-]+/)?(?:skills|agents|instructions)/[A-Za-z0-9_./-]*[A-Za-z0-9_/-]'
$script:refResolved = 0
$script:refUnresolved = [Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
function Resolve-UpstreamRef([string]$Ref) {
    $m = [regex]::Match($Ref, '^\.github/(?:plugins/[a-z0-9-]+/)?(?<kind>skills|agents|instructions)/(?<rest>.*)$')
    $trail = if ($Ref.EndsWith('/')) { '/' } else { '' }
    $parts = @($m.Groups['rest'].Value.Trim('/') -split '/' | Where-Object { $_ })
    if ($parts.Count -eq 0) { return $null }
    switch ($m.Groups['kind'].Value) {
        'skills' {
            for ($i = 0; $i -lt $parts.Count; $i++) {
                if ($skillDirs.Contains($parts[$i])) {
                    $tail = if ($i -lt $parts.Count - 1) { '/' + ($parts[($i + 1)..($parts.Count - 1)] -join '/') } else { '' }
                    return "skills/$($parts[$i])$tail$trail"
                }
            }
        }
        'agents' {
            if ($parts[-1] -match '^(?<s>.+)\.agent\.md$' -and $agentFiles.ContainsKey($Matches['s'])) { return "agents/$($Matches['s']).agent.md" }
        }
        'instructions' {
            if ($parts[-1] -match '^(?<b>.+)\.instructions\.md$') {
                if ($rules.ContainsKey($Matches['b'])) { return "skills/hve-rules/rules/$($Matches['b']).md" }
                if ($squadRules.ContainsKey($Matches['b'])) { return "skills/squad/references/rules/$($Matches['b']).md" }
            }
        }
    }
    return $null
}
function Convert-PluginRefs([string]$Text, [string]$Prefix) {
    $Text = [regex]::Replace($Text, $refPattern, {
            param($mm)
            $r = Resolve-UpstreamRef $mm.Value
            if ($r) { $script:refResolved++; return $Prefix + $r }
            [void]$script:refUnresolved.Add($mm.Value); return $mm.Value
        })
    # Plugin-relative agent paths: upstream nests agents in folders, this plugin does not.
    $Text = [regex]::Replace($Text, '(?<![\w./}$-])agents/(?:[a-z0-9-]+/)*(?<s>[a-z0-9-]+)\.agent\.md', {
            param($mm)
            if ($agentFiles.ContainsKey($mm.Groups['s'].Value)) { return "$($Prefix)agents/$($mm.Groups['s'].Value).agent.md" }
            return $mm.Value
        })
    if ($Prefix) {
        # Text that Claude Code loads (agents, SKILL.md) gets absolute paths through
        # ${CLAUDE_PLUGIN_ROOT}; reference files keep plugin-relative paths.
        $Text = [regex]::Replace($Text, '(?<![\w./}$-])skills/(?<n>[a-z0-9-]+)(?=/)', {
                param($mm)
                if ($skillDirs.Contains($mm.Groups['n'].Value) -or $mm.Groups['n'].Value -eq 'hve-rules') { return $Prefix + $mm.Value }
                return $mm.Value
            })
    }
    $Text
}
$rootPrefix = '${CLAUDE_PLUGIN_ROOT}/'

# ---- 5. Agents ----------------------------------------------------------------------
$toolMap = @{
    'read' = @('Read'); 'search' = @('Grep', 'Glob'); 'edit' = @('Edit', 'Write')
    'execute' = @('Bash'); 'agent' = @('Agent'); 'web' = @('WebFetch', 'WebSearch')
    'skill' = @('Skill'); 'ask_user' = @('AskUserQuestion')
    'microsoft-docs/*' = @('mcp__microsoft-docs__microsoft_docs_search', 'mcp__microsoft-docs__microsoft_docs_fetch', 'mcp__microsoft-docs__microsoft_code_sample_search', 'WebFetch', 'WebSearch')
}
# Copilot-only host tools without a Claude Code counterpart.
$dropTools = @('vscode/memory', 'open_canvas', 'invoke_canvas_action', 'list_canvas_capabilities')
$script:unmappedTools = [Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
$script:missingSkills = [Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)

$exceptions = foreach ($n in ($typeByName.Keys | Sort-Object)) {
    if ((ConvertTo-Kebab $n) -ne $typeByName[$n]) { "  * $n → ``hve-squad:$($typeByName[$n])``" }
}
$common = Get-Content (Join-Path $adapter 'host-notes/common.md') -Raw
$notes = @{}
foreach ($k in 'coordinator', 'worker') {
    $notes[$k] = (Get-Content (Join-Path $adapter "host-notes/$k.md") -Raw).
        Replace('{{AGENT_TYPE_EXCEPTIONS}}', ($exceptions -join "`n")).Replace('{{COMMON_NOTES}}', $common)
}

foreach ($stem in $agentFiles.Keys) {
    $doc = $agentDocs[$stem]; $f = $doc.Fields
    $out = [Collections.Generic.List[string]]::new()
    $out.Add("name: $stem")
    $out.Add("description: $($f['description'])")
    $out.Add("squad-name: $($f['name'].Trim().Trim('"', "'"))")
    if ($f.Contains('model')) {
        $pinText = $f['model'].Trim().Trim('"', "'")
        $out.Add("squad-model: $pinText")
        $alias = [regex]::Match($pinText, '^Claude (?<a>Sonnet|Haiku|Opus|Fable)\b')
        if ($alias.Success) { $out.Add("model: $($alias.Groups['a'].Value.ToLowerInvariant())") }
    }
    if ($f.Contains('tools')) {
        $tools = [Collections.Generic.List[string]]::new()
        foreach ($t in (Get-ListValue $f['tools'])) {
            $mapped = if ($toolMap.ContainsKey($t)) { $toolMap[$t] }
            elseif ($t -match '^(?<srv>[A-Za-z0-9-]+)/(?<tool>[A-Za-z0-9_-]+)$' -and $t -notin $dropTools) {
                # Azure DevOps goes through the plugin's connection-bound server.
                $srv = if ($Matches['srv'] -ceq 'ado') { 'plugin_hve-squad_ado' } else { $Matches['srv'] }
                , "mcp__$($srv)__$($Matches['tool'])"
            }
            else { if ($t -notin $dropTools) { [void]$script:unmappedTools.Add($t) }; @() }
            foreach ($c in $mapped) { if (-not $tools.Contains($c)) { $tools.Add($c) } }
        }
        if (-not $tools.Contains('Skill')) { $tools.Add('Skill') }
        $out.Add("tools: $($tools -join ', ')")
    }
    if ($f.Contains('skills')) {
        $keep = foreach ($s in (Get-ListValue $f['skills'])) {
            if ($skillDirs.Contains($s)) { $s } else { [void]$script:missingSkills.Add("$stem -> $s") }
        }
        if ($keep) { $out.Add("skills:"); foreach ($k in $keep) { $out.Add("  - $k") } }
    }
    if ($f.Contains('disable-model-invocation')) { $out.Add("disable-model-invocation: $($f['disable-model-invocation'].Trim())") }
    $body = Convert-PluginRefs $doc.Body.TrimEnd() $rootPrefix
    if ($f.Contains('agents')) {
        $allowed = foreach ($a in (Get-ListValue $f['agents'])) {
            if ($typeByName.ContainsKey($a)) { "$a (``hve-squad:$($typeByName[$a])``)" } elseif ($a -ne '*') { $a }
        }
        if ($allowed) { $body += "`n`nUpstream lets this agent start these subagents: $(@($allowed) -join ', ')." }
    }
    $kind = if ($stem -eq 'squad-coordinator') { 'coordinator' } else { 'worker' }
    Write-Utf8 (Join-Path $plugin "agents/$stem.agent.md") ("---`n" + ($out -join "`n") + "`n---`n" + $body + "`n" + $notes[$kind])
}

# ---- 6. Skills ----------------------------------------------------------------------
# Skills under a licence other than MIT are copied unchanged, so the port makes no
# adaptation of CC BY, CC BY-SA, Apache or OGL material.
foreach ($n in $skillDirs.Keys) {
    $dest = Join-Path $plugin "skills/$n"
    Copy-Item $skillDirs[$n] $dest -Recurse
    if ($skillLicense[$n] -ne 'MIT') { continue }
    Get-ChildItem $dest -Recurse -File -Filter '*.md' | ForEach-Object {
        $text = [IO.File]::ReadAllText($_.FullName)
        $new = Convert-PluginRefs $text $(if ($_.Name -eq 'SKILL.md') { $rootPrefix } else { '' })
        if ($new -cne $text) { Write-Utf8 $_.FullName $new }
    }
}
Remove-Item (Join-Path $plugin 'skills/squad/extensions') -Recurse -Force -ErrorAction SilentlyContinue
# Packs and external cast: install for Claude Code instead of Copilot. Pack skills
# go through APM with --target claude (.claude/skills); external agents through
# the port's Install-SquadClaudeAgent.ps1, which also converts their frontmatter.
$script:externalAgentRefs = 0; $script:claudeTargetRefs = 0
Get-ChildItem (Join-Path $plugin 'skills/squad') -Recurse -File -Filter '*.md' | ForEach-Object {
    $text = [IO.File]::ReadAllText($_.FullName)
    $new = [regex]::Replace($text, 'apm install (?<src>[^\s`]+\.agent\.md#[0-9a-f]{40}) --target copilot', {
            param($mm) $script:externalAgentRefs++; "squad-ps Install-SquadClaudeAgent.ps1 $($mm.Groups['src'].Value)" })
    $script:claudeTargetRefs += ([regex]::Matches($new, '--target copilot')).Count
    $new = $new.Replace('--target copilot', '--target claude')
    if ($new -cne $text) { Write-Utf8 $_.FullName $new }
}
if ($script:externalAgentRefs -lt 10 -or $script:claudeTargetRefs -lt 100) {
    throw "Pack rewrite found $($script:externalAgentRefs) external agent and $($script:claudeTargetRefs) APM commands; upstream changed."
}
Copy-Item (Join-Path $adapter 'scripts/Install-SquadClaudeAgent.ps1') (Join-Path $plugin 'skills/squad/scripts')
# The squad skill is also invoked straight from the main session (/hve-squad:squad),
# which has no agent charter and therefore none of the agents' host notes.
$squadSkill = Join-Path $plugin 'skills/squad/SKILL.md'
Write-Utf8 $squadSkill (([IO.File]::ReadAllText($squadSkill).TrimEnd()) + "`n" + (Get-Content (Join-Path $adapter 'host-notes/skill.md') -Raw))

# applyTo glob -> POSIX ERE for the hve-rules-gate hook (bash =~). The upstream
# globs use only literals, `*` and `**`; anything else stops the build.
function ConvertTo-RuleRegex([string]$Glob) {
    if ($Glob -match '[{}\[\]?!]') { throw "applyTo glob '$Glob' uses syntax the rules hook does not support." }
    $r = [regex]::Escape($Glob)
    $r = $r.Replace('\*\*/', "`u{1}").Replace('\*\*', "`u{2}").Replace('\*', '[^/]*')
    $r.Replace("`u{1}", '(.*/)?').Replace("`u{2}", '.*')
}
$ruleIndex = [Collections.Generic.List[string]]::new()
$ruleRows = foreach ($base in $rules.Keys) {
    $text = [IO.File]::ReadAllText($rules[$base])
    $doc = Split-Frontmatter $text $base
    if ($doc.Fields['applyTo']) {
        $res = $doc.Fields['applyTo'].Trim().Trim('"', "'") -split '\s*,\s*' | Where-Object { $_ } | ForEach-Object { ConvertTo-RuleRegex $_ }
        $ruleIndex.Add("$base`t^($($res -join '|'))$")
    }
    $glob = if ($doc.Fields['applyTo']) { ($doc.Fields['applyTo'].Trim().Trim('"', "'") -split '\s*,\s*' | ForEach-Object { "``$_``" }) -join ', ' } else { 'on request' }
    $desc = ((($doc.Fields['description'] -replace '^\s*[>|][-+]?', '') -replace '\s+', ' ').Trim().Trim('"', "'")) -replace '\|', '\|'
    New-Item -ItemType Directory -Force -Path (Join-Path $plugin 'skills/hve-rules/rules') | Out-Null
    Write-Utf8 (Join-Path $plugin "skills/hve-rules/rules/$base.md") (Convert-PluginRefs $text '')
    "| [$base](rules/$base.md) | $glob | $desc |"
}
Write-Utf8 (Join-Path $plugin 'skills/hve-rules/SKILL.md') @"
---
name: hve-rules
description: HVE Core rules that GitHub Copilot applies automatically by file path, such as Markdown and writing style, Python, C#, Rust, Bicep, Terraform and the .copilot-tracking artifact formats. A hook names the matching rules when a file is read or changed; use this skill to look rules up ahead of time.
license: MIT
---

# HVE Core rules

GitHub Copilot loads these rules on its own when a file that matches a rule's
``applyTo`` glob is being read or written. In this port the ``hve-rules-gate``
hook does the same job: the first time you read or change a matching file, it
names the rules to read, and it turns away changes until you have read them
(at most three times per rule and agent). Use this table to look rules up ahead of time. "on request" rules apply
when a task or another rule names them. The rule files are in ```${CLAUDE_SKILL_DIR}/rules/``.

| Rule | Applies to | Purpose |
|---|---|---|
$($ruleRows -join "`n")
"@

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
# Pack skills: install with APM for Claude Code and find them in Claude's skill folders.
Edit-Exact 'Install-SquadPackResources.ps1' `
    '(?: --target copilot)?(?=`|;|$)' '(?: --target (?:copilot|claude))?(?=`|;|$)'
Edit-Exact 'Install-SquadPackResources.ps1' `
    "arguments = @('install', `$apm.Groups['source'].Value, '--target', 'copilot')" `
    "arguments = @('install', `$apm.Groups['source'].Value, '--target', 'claude')"
Edit-Exact 'Install-SquadPackResources.ps1' `
    'display = "apm install $($apm.Groups[''source''].Value) --target copilot"' `
    'display = "apm install $($apm.Groups[''source''].Value) --target claude"'
Edit-Exact 'SquadAgentDiscovery.ps1' `
    "`$paths += @('.agents/skills', '.github/skills', '.copilot/skills')" `
    "`$paths += @('.claude/skills', '.agents/skills', '.github/skills', '.copilot/skills')"
Edit-Exact 'SquadAgentDiscovery.ps1' `
    "        `$paths += @(`n            (Join-Path `$copilotHome 'skills')," `
    "        `$claudeHome = if (`$env:CLAUDE_CONFIG_DIR) { [IO.Path]::GetFullPath(`$env:CLAUDE_CONFIG_DIR) } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) '.claude' }`n        `$paths += @(`n            (Join-Path `$claudeHome 'skills'),`n            (Join-Path `$copilotHome 'skills'),"
Edit-Exact 'Resolve-SquadModelRoute.ps1' $loopName $loopNameNew
Edit-Exact 'Resolve-SquadModelRoute.ps1' `
    '$lines[$i] -match ''^model:\s*(.+?)\s*$'') { $model = (($Matches[1]' `
    '$lines[$i] -match ''^(squad-)?model:\s*(.+?)\s*$'') { if ($Matches[1] -or -not $model) { $model = (($Matches[2]'
Edit-Exact 'Resolve-SquadModelRoute.ps1' `
    "-replace '\s*\((?:copilot|github|anthropic|openai)\)\s*$', '').Trim() }`n        }`n        if (`$name -ceq `$AgentName) { return `$model }" `
    "-replace '\s*\((?:copilot|github|anthropic|openai)\)\s*$', '').Trim() } }`n        }`n        if (`$name -ceq `$AgentName) { return `$model }"
# Connection-bound Azure DevOps server. The agents use the tool names of
# @azure-devops/mcp 2.8 (2.10 merged them), so pin that line; and hand the
# binding's credential to the server, which otherwise signs in as the user.
$adoPin = '2.8.1'
$adoFile = Join-Path $plugin 'skills/squad/scripts/SquadProviderAdapter.psm1'
$adoText = [IO.File]::ReadAllText($adoFile)
if (([regex]::Matches($adoText, [regex]::Escape("`$argsList.Add('@azure-devops/mcp')"))).Count -ne 1) { throw 'Patch for SquadProviderAdapter.psm1 expected 1 match; upstream changed.' }
Write-Utf8 $adoFile $adoText.Replace("`$argsList.Add('@azure-devops/mcp')", "`$argsList.Add('@azure-devops/mcp@$adoPin')")
Edit-Exact 'Invoke-SquadProviderAdapter.ps1' `
    "            Push-Location -LiteralPath `$repoFull`n            try {`n                `$launchCommand = [string]`$launch.launchSpec.command" `
    @'
            # hve-squad-claude: @azure-devops/mcp reads its credential from
            # PERSONAL_ACCESS_TOKEN (--authentication pat) or ADO_MCP_AUTH_TOKEN
            # (envvar), never from the binding's variable; without the flag it
            # signs in interactively, that is as the user.
            $launchArgs = @($launch.launchSpec.args)
            if ($Provider -ceq 'azure-devops') {
                $credential = [Environment]::GetEnvironmentVariable($selectedEnvironmentName)
                foreach ($n in 'PERSONAL_ACCESS_TOKEN', 'ADO_MCP_AUTH_TOKEN') { [Environment]::SetEnvironmentVariable($n, $null) }
                if ($env:HVE_SQUAD_ADO_AUTH -ceq 'bearer') {
                    [Environment]::SetEnvironmentVariable('ADO_MCP_AUTH_TOKEN', $credential)
                    $launchArgs += @('--authentication', 'envvar')
                }
                else {
                    [Environment]::SetEnvironmentVariable('PERSONAL_ACCESS_TOKEN', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(":$credential")))
                    $launchArgs += @('--authentication', 'pat')
                }
            }
            Push-Location -LiteralPath $repoFull
            try {
                $launchCommand = [string]$launch.launchSpec.command
'@.TrimEnd()
Edit-Exact 'Invoke-SquadProviderAdapter.ps1' '& $launchCommand @($launch.launchSpec.args)' '& $launchCommand @launchArgs'
foreach ($f in 'Test-SquadClaudeConnection.ps1', 'Test-SquadClaudeAction.ps1', 'Start-SquadCloudMcp.ps1', 'SquadClaudeCloud.psm1') {
    Copy-Item (Join-Path $adapter "scripts/$f") (Join-Path $plugin 'skills/squad/scripts')
}
# Cloud descriptors: none shipped, only the folder's README and a template.
Copy-Item (Join-Path $adapter 'clouds') (Join-Path $plugin 'clouds') -Recurse

# ---- 7. Hooks and helper --------------------------------------------------------
foreach ($s in 'session-start-check', 'impactful-action-gate', 'state-write-guard') {
    Copy-Item (Join-Path $cb "hooks/scripts/$s.sh") (Join-Path $plugin 'hooks/scripts')
}
Copy-Item (Join-Path $adapter 'hooks/claude-adapter.sh') (Join-Path $plugin 'hooks')
Copy-Item (Join-Path $adapter 'hooks/hve-rules-gate.sh') (Join-Path $plugin 'hooks')
Write-Utf8 (Join-Path $plugin 'hooks/hve-rules.tsv') (($ruleIndex -join "`n") + "`n")
Copy-Item (Join-Path $adapter 'bin/squad-ps') (Join-Path $plugin 'bin')
Copy-Item (Join-Path $adapter 'bin/hve-mcp-host') (Join-Path $plugin 'bin')
Copy-Item (Join-Path $adapter 'hooks/hve-connection-gate.sh') (Join-Path $plugin 'hooks')
Copy-Item (Join-Path $adapter 'hooks/hve-turn-guard.sh') (Join-Path $plugin 'hooks')
Copy-Item (Join-Path $adapter 'hooks/hve-action-gate.sh') (Join-Path $plugin 'hooks')
Copy-Item (Join-Path $adapter 'hooks/hve-clouds.sh') (Join-Path $plugin 'hooks')
# Connection-bound MCP servers; without HVE_SQUAD_ADO_BINDING / HVE_SQUAD_CLOUD_BINDING
# they have no tools. `cloud` starts whatever cloud descriptor the binding names.
$mcp = [ordered]@{ mcpServers = [ordered]@{
        ado   = [ordered]@{ command = 'bash'; args = @('${CLAUDE_PLUGIN_ROOT}/bin/hve-mcp-host', 'ado') }
        cloud = [ordered]@{ command = 'bash'; args = @('${CLAUDE_PLUGIN_ROOT}/bin/hve-mcp-host', 'cloud') }
    } }
Write-Utf8 (Join-Path $plugin '.mcp.json') (($mcp | ConvertTo-Json -Depth 5) + "`n")
# Plugin icon (adapter/make-icon.py draws it); the validator finds it at this path.
Copy-Item (Join-Path $adapter 'icon.png') (Join-Path $plugin '.claude-plugin/icon.png')
$hook = { param($ev, $stem) [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/claude-adapter.sh`" $ev $stem"; timeout = 10 } }
$gate = [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/hve-rules-gate.sh`""; timeout = 10 }
$turnGuard = [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/hve-turn-guard.sh`""; timeout = 10 }
$connGate = [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/hve-connection-gate.sh`""; timeout = 30 }
$actionGate = [ordered]@{ type = 'command'; command = "bash `"`${CLAUDE_PLUGIN_ROOT}/hooks/hve-action-gate.sh`""; timeout = 30 }
$hooks = [ordered]@{
    hooks = [ordered]@{
        SessionStart = @(
            [ordered]@{ hooks = @(& $hook 'SessionStart' 'session-start-check') }
            [ordered]@{ matcher = 'clear|compact'; hooks = @($gate) }
        )
        PreToolUse   = @(
            [ordered]@{ matcher = 'Bash|PowerShell'; hooks = @(& $hook 'PreToolUse' 'impactful-action-gate') }
            [ordered]@{ matcher = 'Bash|PowerShell'; hooks = @($actionGate) }
            [ordered]@{ matcher = 'Write|Edit'; hooks = @(& $hook 'PreToolUse' 'state-write-guard') }
            [ordered]@{ matcher = 'Write|Edit|MultiEdit|NotebookEdit'; hooks = @($gate) }
            [ordered]@{ matcher = 'Bash|mcp__.*'; hooks = @($connGate) }
            [ordered]@{ matcher = 'Bash|Agent|Task'; hooks = @($turnGuard) }
        )
        PostToolUse  = @(
            [ordered]@{ matcher = 'Read'; hooks = @($gate) }
            [ordered]@{ matcher = 'Bash|Agent|Task'; hooks = @($turnGuard) }
        )
        Stop         = @(
            [ordered]@{ hooks = @($turnGuard) }
        )
        SubagentStop = @(
            [ordered]@{ hooks = @($turnGuard) }
        )
    }
}
Write-Utf8 (Join-Path $plugin 'hooks/hooks.json') (($hooks | ConvertTo-Json -Depth 10) + "`n")

# PowerShell 7.6 (LTS) is the minimum: 7.4 and 7.5 ran on .NET 8 and 9, both out of
# support since 2026-11-10, and upstream already calls 7.5-only parameters such as
# `ConvertFrom-Json -DateKind` unguarded. Raise every shipped script's `#Requires` so
# an older pwsh stops with PowerShell's own message instead of failing halfway.
# Bundle manifests keep upstream's `minimumPowerShell` value (exchange format), and
# templates keep theirs: they become connector runners in the user's repository.
foreach ($file in Get-ChildItem $plugin -Recurse -File -Include '*.ps1', '*.psm1' | Where-Object { $_.FullName -notmatch '[\\/]templates[\\/]' }) {
    $text = [IO.File]::ReadAllText($file.FullName)
    $raised = [regex]::Replace($text, '(?m)^#Requires -Version 7\.[0-5](?=\s*$)', '#Requires -Version 7.6')
    if ($raised -cne $text) { Write-Utf8 $file.FullName $raised }
}

# ---- 8. Manifests, licences, readme ---------------------------------------------
# Publisher of this port (port.json), not Microsoft: issues about the port belong here.
$publisher = if ($port.publisher) { "$($port.publisher)" } else { 'Unofficial HVE Squad port' }
if (-not $port.repository) {
    Write-Warning 'port.json has no repository: homepage falls back to upstream. Fill it in before publishing.'
}
# SPDX expression covering every licence a shipped skill declares.
$spdx = [Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
foreach ($l in $skillLicense.Values) { foreach ($id in ($l -split '\s+AND\s+')) { if ($id -ne 'MIT') { [void]$spdx.Add($id.Trim()) } } }
$licenseExpr = (@('MIT') + @($spdx)) -join ' AND '
$manifest = [ordered]@{
    name        = 'hve-squad'
    version     = $version
    description = 'Unofficial Claude Code port of HVE Squad (microsoft/hve-squad): a coordinator that casts a squad from eleven profiles (default, full, security, design, accessibility, architecture, azure, modernization, compliance, operations, product), gated Research-Plan-Implement-Review, and squad state under .copilot-tracking/squad/. All thirteen packs; their skills install with APM (--target claude), external agents are converted for Claude Code on install. Squad agents reach Azure DevOps, Azure, GitHub and clouds described by cloud descriptors through connection bindings, not the user''s own logins.'
    author      = [ordered]@{ name = $publisher }
    homepage    = if ($port.repository) { "$($port.repository)" } else { 'https://github.com/microsoft/hve-squad' }
    license     = $licenseExpr
    keywords    = @('hve', 'hve-squad', 'multi-agent', 'rpi')
}
if ($port.repository) { $manifest['repository'] = "$($port.repository)" }
Write-Utf8 (Join-Path $plugin '.claude-plugin/plugin.json') (($manifest | ConvertTo-Json -Depth 5) + "`n")
$market = [ordered]@{
    name    = $MarketplaceName
    owner   = [ordered]@{ name = $publisher }
    description = 'Unofficial Claude Code conversion of HVE Squad (microsoft/hve-squad): all eleven profiles and thirteen packs; squad agents work through connection bindings.'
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
$licenseRows = foreach ($n in $skillLicense.Keys) { if ($skillLicense[$n] -ne 'MIT') { "| skills/$n | $($skillLicense[$n]) |" } }
Write-Utf8 (Join-Path $plugin 'PORT-NOTICE.md') @"
# Unofficial port

This plugin is an unofficial, automated conversion of HVE Squad $($upstream.version)
(https://github.com/microsoft/hve-squad) and its pinned HVE Core content
(https://github.com/microsoft/hve-core) for Claude Code. It is not published,
endorsed or supported by Microsoft. Upstream licences and notices are kept in
LICENSE.TXT, NOTICE and third-party/.

## Licences

Content is MIT-licensed (Copyright (c) Microsoft Corporation) unless a skill's
SKILL.md declares otherwise. These skills declare other licences and are copied
**unchanged**; their attribution is in the skill itself and in NOTICE and
third-party/:

| Skill | Licence |
|---|---|
$($licenseRows -join "`n")

## Changes made by the conversion

* Agents: frontmatter rewritten for Claude Code (kebab-case names, model aliases,
  tool names, MCP tool names, preloaded skills) with the original name and model
  kept in squad-name and squad-model; agents moved to agents/<file stem>.agent.md;
  upstream subagent lists turned into a sentence; a "Claude Code Host Adapter"
  section appended.
* Paths: references to HVE Core source paths (.github/skills, .github/agents,
  .github/instructions) rewritten to this plugin's layout in agents and in
  MIT-licensed skills and rules.
* Skills flattened to skills/<name>/. HVE Core rules (Copilot instructions)
  collected in the skills/hve-rules skill; the hooks/hve-rules-gate.sh hook
  added by this port makes agents read the matching rules before they change
  a file.
* SquadCoordinator.psm1, Write-SquadHandoff.ps1 and Resolve-SquadModelRoute.ps1
  read squad-name/squad-model; three hook scripts wrapped by
  hooks/claude-adapter.sh; bin/squad-ps added.
* Connections: .mcp.json starts the Azure DevOps server through the upstream
  isolated host (bin/hve-mcp-host), pinned to @azure-devops/mcp 2.8.1 and given
  the binding's own credential (Invoke-SquadProviderAdapter.ps1 patched);
  agents use it as mcp__plugin_hve-squad_ado__*. The hooks/hve-connection-gate.sh
  hook keeps squad agents on their bindings for MCP calls and az/azd/gh.
* Clouds: no cloud beyond upstream's is built in. Port-format cloud descriptors
  (clouds/README.md) tell hve-connection-gate which CLIs belong to a cloud and how
  to isolate them, tell hooks/hve-action-gate.sh which commands are impactful, and
  tell the `cloud` MCP server (bin/hve-mcp-host cloud) what to start. Bindings for
  such clouds are ordinary upstream generic-mcp bindings; connections.json keeps the
  upstream schema. hve-action-gate also asks before terraform destroy and OpenTofu
  apply/destroy, which the upstream impactful-action-gate does not cover.
* Turn completion: the hooks/hve-turn-guard.sh hook makes the coordinator
  write each handoff from a payload file and prove it with
  Test-SquadTurnCompletion.ps1 before it finishes (coordinator-runtime.md,
  section 5). It also holds the next stage until the returned stage or wave
  has its handoff (in autopilot, also while another stage still runs), and keeps the payload of an unproven turn from being
  deleted.
* Packs: install commands in the roster catalogs target Claude Code
  (apm install ... --target claude); external agents are fetched, pinned by
  commit, from their source repository and converted for Claude Code by
  skills/squad/scripts/Install-SquadClaudeAgent.ps1 when a user installs them.
  They are not bundled.
* PowerShell: 7.6 (LTS) or later. The scripts' #Requires is raised from
  upstream's 7.4 (7.4 and 7.5 are out of support; upstream uses 7.5-only
  parameters); bundle manifests and connector-runner templates keep
  upstream's values.
* Not included: Copilot-only extensions.

$provenance
"@

if ($pinnedBuild) { Remove-Item $cb -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host "Claude plugin written to $plugin (version $version)"
Write-Host "Marketplace file: $(Join-Path $MarketplaceRoot '.claude-plugin/marketplace.json') (source ./$pluginSource)"
Write-Host "Licence: $licenseExpr"
Write-Host "Path references rewritten: $script:refResolved; left unchanged (user repository or not shipped): $($script:refUnresolved.Count)"
if ($script:unmappedTools.Count) { Write-Host "Tools without a Claude Code counterpart, dropped: $($script:unmappedTools -join ', ')" }
if ($script:missingSkills.Count) { Write-Host "Preloaded skills not shipped, dropped: $($script:missingSkills -join '; ')" }
Write-Host ("Agents: {0}  Skills: {1}" -f (Get-ChildItem (Join-Path $plugin 'agents')).Count, (Get-ChildItem (Join-Path $plugin 'skills') -Directory).Count)
