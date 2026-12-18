#!/usr/bin/env pwsh
# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.6

<#
.SYNOPSIS
    Starts the MCP server of a described cloud for one connection binding (bin/hve-mcp-host cloud).
.DESCRIPTION
    Resolves the upstream generic-mcp binding named by -ConnectionBindingId, finds the cloud
    descriptor whose id is the binding's serverId (plugin or user folder only: a project
    descriptor never chooses what is started), and runs the descriptor's mcp.command with
    its args and env. Placeholders are filled from the binding's pinned target. The
    binding's credential (authRef env:<name>) is handed over as mcp.credentialEnv, and
    the authRef variable itself and every variable the descriptor's CLI isolation clears
    are removed first. The calls themselves are checked per agent by hve-connection-gate.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ConnectionBindingId,
    [string]$RepoRoot = (Get-Location).ProviderPath,
    [string]$SquadRoot = '.copilot-tracking/squad',
    [string]$Role = ''
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'SquadConnectionBinding.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'SquadClaudeCloud.psm1') -Force

$res = Resolve-SquadConnectionBindingInternal -RepoRoot $RepoRoot -SquadRoot $SquadRoot -Provider 'generic-mcp' -Operation 'read' `
    -Role $Role -RequestedConnectionBinding $ConnectionBindingId -OverrideSource workflow -SessionId 'claude-cloud-host'
if ($res.status -ne 'resolved' -or $null -eq $res.snapshot) {
    [Console]::Error.WriteLine("hve-mcp-host: binding '$ConnectionBindingId' did not resolve: $($res.reasonCode) $(@($res.errors) -join ' ')")
    exit 1
}
$snap = $res.snapshot
$cloud = @((Get-SquadCloudDescriptors $RepoRoot).Clouds | Where-Object { $_.Id -ceq [string]$snap.serverId -and $_.Source -ne 'project' })
if (-not $cloud.Count -or -not $cloud[0].Descriptor['mcp']) {
    [Console]::Error.WriteLine("hve-mcp-host: no plugin or user cloud descriptor '$($snap.serverId)' with an mcp section.")
    exit 1
}
$d = $cloud[0].Descriptor
$mcp = $d['mcp']
$credVar = Get-SquadCloudCredentialVariable $snap
$credential = [Environment]::GetEnvironmentVariable($credVar)

$clear = @($credVar)
if ($d['cli'] -and $d['cli']['isolation']) {
    $clear += @($d['cli']['isolation']['unset'] | Where-Object { $_ })
    if ($d['cli']['isolation']['credentialEnv']) { $clear += $d['cli']['isolation']['credentialEnv'] }
}
foreach ($n in ($clear | Select-Object -Unique)) { [Environment]::SetEnvironmentVariable($n, $null) }
if ($mcp['env']) { foreach ($k in $mcp['env'].Keys) { [Environment]::SetEnvironmentVariable($k, (Expand-SquadCloudTemplate $mcp['env'][$k] $snap)) } }
if ($mcp['credentialEnv']) { [Environment]::SetEnvironmentVariable($mcp['credentialEnv'], $credential) }

$launchArgs = @(@($mcp['args'] | Where-Object { $null -ne $_ }) | ForEach-Object { Expand-SquadCloudTemplate $_ $snap })
& $mcp['command'] @launchArgs
exit $LASTEXITCODE
