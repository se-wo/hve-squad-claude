#!/usr/bin/env pwsh
# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.4

<#
.SYNOPSIS
    Decides whether a squad agent may use an external connection, for the hve-connection-gate hook.
.DESCRIPTION
    Reads a Claude Code PreToolUse event from stdin and writes the hook answer to stdout.

    * MCP call to the plugin's bound Azure DevOps server (mcp__plugin_hve-squad_ado__*):
      re-resolves the binding named in HVE_SQUAD_ADO_BINDING for the calling agent's
      squad roles, then checks the call with the upstream invocation validator
      (operation allowed, explicit project equal to the bound project, and so on).
    * Bash command running az, azd or gh: resolves the binding for the agent's roles
      and provider. With a binding the command is rewritten to use that binding's own
      CLI configuration folder (and, for gh, the binding's token); without one the
      user is asked, or the command is turned away, as HVE_SQUAD_CLI_GATE says.

    The agent's squad roles come from the roster catalog and, when a squad exists,
    team.md: every role whose primary or alternate agent is the calling agent.

    With -CliLogin <bindingId> it prints the binding's own CLI folder and how to sign
    in there once (Azure) or which variable holds the token (GitHub).
#>
[CmdletBinding()]
param(
    [string]$InputJson,
    [string]$CliLogin,
    [string]$RepoRoot
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$scriptRoot = $PSScriptRoot
Import-Module (Join-Path $scriptRoot 'SquadCoordinator.psm1') -Force
Import-Module (Join-Path $scriptRoot 'SquadConnectionBinding.psm1') -Force
Import-Module (Join-Path $scriptRoot 'SquadProviderAdapter.psm1') -Force

function Out-Decision([string]$Decision, [string]$Reason, [string]$Command) {
    $o = [ordered]@{ hookEventName = 'PreToolUse' }
    if ($Decision) { $o.permissionDecision = $Decision; $o.permissionDecisionReason = $Reason }
    if ($Command) { $o.updatedInput = [ordered]@{ command = $Command } }
    [ordered]@{ hookSpecificOutput = $o } | ConvertTo-Json -Depth 5 -Compress
    exit 0
}

function Get-AgentIdentity([string]$AgentType, [string]$RepoRoot) {
    $file = if ($AgentType -like 'hve-squad:*') {
        Join-Path $scriptRoot "../../../agents/$($AgentType.Substring(10)).agent.md"
    } else { Join-Path $RepoRoot ".claude/agents/$AgentType.agent.md" }
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
    $front = [regex]::Match(([IO.File]::ReadAllText($file) -replace "`r`n", "`n"), '\A---\n(?<f>.*?)\n---', 'Singleline').Groups['f'].Value
    $m = [regex]::Match($front, '(?m)^squad-name:[ \t]*(?<v>[^\n]+)$')
    if (-not $m.Success) { $m = [regex]::Match($front, '(?m)^name:[ \t]*(?<v>[^\n]+)$') }
    if ($m.Success) { $m.Groups['v'].Value.Trim().Trim('"', "'") } else { $null }
}

function Get-AgentRoles([string]$Identity, [string]$RepoRoot, [string]$SquadRoot) {
    $roles = [Collections.Generic.List[string]]::new()
    foreach ($row in (Get-SquadInitData -RepoRoot $RepoRoot).cast) {
        $names = @([string]$row['Primary Agent (`name:`)']) + @(([string]$row['Alternate Agents (`name:`)']) -split ',' | ForEach-Object { $_.Trim().Trim('`') })
        if ($names -ccontains $Identity -and -not $roles.Contains($row.Role)) { $roles.Add($row.Role) }
    }
    $team = Join-Path $RepoRoot $SquadRoot 'team.md'
    if (Test-Path -LiteralPath $team -PathType Leaf) {
        try {
            foreach ($row in (Get-SquadRoster -SquadRoot (Join-Path $RepoRoot $SquadRoot))) {
                if ($row['Agent Name (Primary)'] -ceq $Identity -and -not $roles.Contains($row.Role)) { $roles.Add($row.Role) }
            }
        } catch { }
    }
    $roles.ToArray()
}

function Resolve-ForRoles([string[]]$Roles, [hashtable]$Query) {
    $last = $null
    foreach ($r in $Roles) {
        $res = Resolve-SquadConnectionBindingInternal @Query -Role $r
        if ($res.status -eq 'resolved' -and $null -ne $res.snapshot) {
            # The upstream resolver skips the role check for an empty role; without a
            # squad role only a binding open to every role ("*") applies.
            if ($r -or @($res.snapshot.allowedRoles) -contains '*') { return $res }
            $res = [pscustomobject]@{ status = 'blocked'; reasonCode = 'connection-binding-unauthorized-role'; snapshot = $null
                errors = @("The agent holds no squad role and binding '$($res.snapshot.bindingId)' is limited to roles: $(@($res.snapshot.allowedRoles) -join ', ').") }
        }
        $last = $res
    }
    $last
}

# Azure DevOps MCP 2.8 tool names: reads start with get/list/search/query or are
# search_* / *_my_*; everything else changes something.
function Get-AdoOperation([string]$Tool) {
    $upstream = Get-SquadToolRequiredOperation -Provider 'azure-devops' -ToolName $Tool -DefaultOperation 'read'
    if ($upstream -ne 'read') { return $upstream }
    if ($Tool -match '^(?:[a-z]+_)?(?:get|list|search|query|my)_' -or $Tool -match '^search_' -or $Tool -match '_my_') { 'read' } else { 'write' }
}

function Get-CliOperation([string]$Tool, [string]$Command) {
    $segment = ([regex]::Match($Command, "(?:^|[;&|(]|\s)$Tool\s+(?<rest>[^;&|]*)")).Groups['rest'].Value
    $words = @($segment -split '\s+' | Where-Object { $_ -and $_ -notmatch '^-' } | Select-Object -First 4)
    if ($Tool -eq 'gh') {
        if ($words.Count -ge 1 -and $words[0] -eq 'api') {
            if ($segment -match '(?:^|\s)(?:-X|--method)\s*(?!GET\b)[A-Z]+' -or $segment -match '(?:^|\s)(?:-f|-F|--field|--raw-field|--input)\s') { return 'write' }
            return 'read'
        }
        if ($words.Count -ge 2 -and $words[1] -match '^(view|list|status|diff|checks|search|watch|download)$') { return 'read' }
        if ($words.Count -ge 1 -and $words[0] -match '^(status|search|browse|version|help)$') { return 'read' }
        return 'write'
    }
    $verbs = @($words | Where-Object { $_ -match '^(list|show|get-[a-z-]+|query|exists|what-if|validate|version|help|wait)$' })
    if ($verbs.Count -gt 0 -or ($words.Count -ge 2 -and $words[0] -eq 'account' -and $words[1] -match '^(show|list)$')) { 'read' } else { 'write' }
}

function Get-CliRoot {
    if ($env:HVE_SQUAD_CLI_ROOT) { return $env:HVE_SQUAD_CLI_ROOT }
    $state = if ($env:XDG_STATE_HOME) { $env:XDG_STATE_HOME } elseif ($IsWindows) { $env:LOCALAPPDATA } else { Join-Path $HOME '.local/state' }
    Join-Path $state 'hve-squad/cli'
}

function Get-CliPrefix($Snapshot) {
    $dir = Join-Path (Get-CliRoot) ("{0}-{1}" -f $Snapshot.bindingId, ([string]$Snapshot.targetFingerprint -replace '^sha256:', '').Substring(0, 12))
    $q = { param($v) "'" + ([string]$v -replace "'", "'\''") + "'" }
    switch ([string]$Snapshot.provider) {
        'azure' {
            "export AZURE_CONFIG_DIR=$(& $q (Join-Path $dir 'azure')) AZD_CONFIG_DIR=$(& $q (Join-Path $dir 'azd')); " +
            'unset AZURE_CLIENT_ID AZURE_CLIENT_SECRET AZURE_CLIENT_CERTIFICATE_PATH AZURE_FEDERATED_TOKEN_FILE AZURE_USERNAME AZURE_PASSWORD; '
        }
        'github' {
            $var = ([string]$Snapshot.authRef) -replace '^(?i)env:', ''
            if ($var -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "authRef '$($Snapshot.authRef)' is not an env:<name> reference." }
            "export GH_CONFIG_DIR=$(& $q (Join-Path $dir 'gh')) GH_HOST=$(& $q $Snapshot.target.host) GH_REPO=$(& $q ("{0}/{1}" -f $Snapshot.target.account, $Snapshot.target.repository)); " +
            "unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; if [ -n `"`${$var`:-}`" ]; then export GH_TOKEN=`"`$$var`"; fi; "
        }
    }
}

if ($CliLogin) {
    $root = if ($RepoRoot) { $RepoRoot } elseif ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { (Get-Location).ProviderPath }
    $res = Resolve-SquadConnectionBindingInternal -RepoRoot $root -SquadRoot $(if ($env:HVE_SQUAD_ROOT) { $env:HVE_SQUAD_ROOT } else { '.copilot-tracking/squad' }) `
        -RequestedConnectionBinding $CliLogin -OverrideSource interactive -SessionId 'claude-gate'
    if ($res.status -ne 'resolved') { Write-Error "Binding '$CliLogin': $($res.reasonCode) $(@($res.errors) -join ' ')"; exit 1 }
    $snap = $res.snapshot
    $prefix = Get-CliPrefix $snap
    if (-not $prefix) { Write-Error "Binding '$CliLogin' is for provider '$($snap.provider)'; only azure and github bindings have a CLI folder."; exit 1 }
    $dir = Split-Path ([regex]::Match($prefix, "='(?<d>[^']+)'").Groups['d'].Value)
    if ($snap.provider -eq 'azure') {
        $cfg = Join-Path $dir 'azure'
        @"
Binding '$CliLogin' (Azure, subscription $($snap.target.subscriptionId)): squad agents run az with AZURE_CONFIG_DIR=$cfg
Sign in there once, in your own terminal, with an identity limited to this target, for example a service principal:

  AZURE_CONFIG_DIR='$cfg' az login --service-principal --tenant $($snap.target.tenantId) --username <appId> --certificate <path-to-pem>
  AZURE_CONFIG_DIR='$cfg' az account set --subscription $($snap.target.subscriptionId)

For azd: AZD_CONFIG_DIR='$(Join-Path $dir 'azd')' azd auth login ...
"@
    }
    else {
        @"
Binding '$CliLogin' (GitHub, $($snap.target.account)/$($snap.target.repository)): squad agents run gh with GH_CONFIG_DIR=$(Join-Path $dir 'gh')
and GH_TOKEN taken from the variable $((([string]$snap.authRef) -replace '^(?i)env:', '')). Set that variable, holding a token limited to this repository,
in the environment Claude Code starts in. No gh login is needed.
"@
    }
    exit 0
}

try {
    $raw = if ($InputJson) { $InputJson } else { [Console]::In.ReadToEnd() }
    $event = $raw | ConvertFrom-Json -AsHashtable
    $agentType = [string]$event['agent_type']
    $toolName = [string]$event['tool_name']
    $toolInput = $event['tool_input']
    $repoRoot = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [string]$event['cwd'] }
    $squadRoot = if ($env:HVE_SQUAD_ROOT) { $env:HVE_SQUAD_ROOT } else { '.copilot-tracking/squad' }

    $identity = Get-AgentIdentity $agentType $repoRoot
    $roles = @(if ($identity) { Get-AgentRoles $identity $repoRoot $squadRoot })
    $who = if ($identity) { "$identity ($agentType)" } else { $agentType }
    $roleText = if ($roles.Count) { $roles -join ', ' } else { 'none' }
    # An agent outside the squad roster can still use a binding with allowedRoles ["*"].
    $tryRoles = @(if ($roles.Count) { $roles } else { '' })
    $base = @{ RepoRoot = $repoRoot; SquadRoot = $squadRoot; SessionId = 'claude-gate'; OverrideSource = 'workflow' }

    if ($toolName -like 'mcp__plugin_hve-squad_ado__*') {
        $tool = $toolName.Substring('mcp__plugin_hve-squad_ado__'.Length)
        $binding = [string]$env:HVE_SQUAD_ADO_BINDING
        if (-not $binding) { Out-Decision 'deny' 'No Azure DevOps binding is selected (HVE_SQUAD_ADO_BINDING is empty). Tell the user; do not use another way to reach Azure DevOps.' }
        $op = Get-AdoOperation $tool
        $res = Resolve-ForRoles $tryRoles ($base + @{ Provider = 'azure-devops'; Operation = $op; RequestedConnectionBinding = $binding })
        if ($null -eq $res -or $res.status -ne 'resolved') {
            Out-Decision 'deny' ("Azure DevOps binding '{0}' does not allow {1} for {2} (roles: {3}): {4} {5}" -f $binding, $op, $who, $roleText, $res.reasonCode, (@($res.errors) -join ' '))
        }
        $check = Test-SquadProviderInvocation -Snapshot $res.snapshot -ToolName $tool -Operation $op -ToolParameters $toolInput
        if ($check.status -ne 'ok') {
            Out-Decision 'deny' ("Call rejected by binding '{0}' ({1}): {2} Pass project '{3}' explicitly and stay inside the bound target." -f $binding, $check.reasonCode, (@($check.errors) -join ' '), $res.snapshot.target.project)
        }
        exit 0
    }

    if ($toolName -eq 'Bash') {
        $command = [string]$toolInput['command']
        $tools = @([regex]::Matches($command, '(?:^|[;&|(`]|\$\(|\bsudo\s+|\benv\s+|\bexec\s+|\btime\s+|\bxargs\s+)\s*(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*(?<t>az|azd|gh)(?=\s|$)') |
                ForEach-Object { $_.Groups['t'].Value } | Select-Object -Unique)
        if (-not $tools.Count) { exit 0 }
        $prefix = ''; $missing = [Collections.Generic.List[string]]::new()
        foreach ($provider in @($tools | ForEach-Object { if ($_ -eq 'gh') { 'github' } else { 'azure' } } | Select-Object -Unique)) {
            $op = (@($tools | Where-Object { ($provider -eq 'github') -eq ($_ -eq 'gh') } | ForEach-Object { Get-CliOperation $_ $command }) -contains 'write') ? 'write' : 'read'
            $res = Resolve-ForRoles $tryRoles ($base + @{ Provider = $provider; Operation = $op })
            if ($null -ne $res -and $res.status -eq 'resolved') { $prefix += Get-CliPrefix $res.snapshot; continue }
            $why = "$($res.reasonCode): $(@($res.errors) -join ' ')"
            $missing.Add("$provider $op ($why)")
        }
        if ($missing.Count) {
            $policy = if ($env:HVE_SQUAD_CLI_GATE) { $env:HVE_SQUAD_CLI_GATE.ToLowerInvariant() } else { 'ask' }
            $reason = "Squad agent $who (roles: $roleText) has no connection binding for $($missing -join '; '). The command would run with the user's own az/gh login."
            if ($policy -eq 'deny') { Out-Decision 'deny' "$reason Bindings are set up with hve-squad:squad-connection-setup." }
            if ($policy -eq 'ask') { Out-Decision 'ask' $reason $(if ($prefix) { $prefix + $command }) }
        }
        if ($prefix) { Out-Decision '' '' ($prefix + $command) }
        exit 0
    }
    exit 0
}
catch {
    Out-Decision 'deny' "hve-connection-gate could not check this call: $($_.Exception.Message)"
}
