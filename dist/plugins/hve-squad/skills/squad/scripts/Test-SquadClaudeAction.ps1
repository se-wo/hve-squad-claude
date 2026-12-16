#!/usr/bin/env pwsh
# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.4

<#
.SYNOPSIS
    Impactful-action check for the hve-action-gate hook: what the upstream gate does not know.
.DESCRIPTION
    Reads a Claude Code PreToolUse event (Bash or PowerShell) from stdin. Asks the user
    first when the command is impactful under a cloud descriptor (cli.impactfulPattern,
    impactfulPatterns) or under the cloud-neutral IaC rules the upstream
    impactful-action-gate lacks: terraform destroy, tofu apply and tofu destroy.
    Applies to every session, like the upstream gate. Writes nothing otherwise.
#>
[CmdletBinding()]
param([string]$InputJson)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'SquadClaudeCloud.psm1') -Force

try {
    $raw = if ($InputJson) { $InputJson } else { [Console]::In.ReadToEnd() }
    $event = $raw | ConvertFrom-Json -AsHashtable
    $command = [string]$event['tool_input']['command']
    if (-not $command) { exit 0 }
    $repoRoot = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { [string]$event['cwd'] }
    $loaded = Get-SquadCloudDescriptors $repoRoot
    $reasons = @(Get-SquadCloudImpactfulReasons $command $loaded.Clouds)
    if ($reasons.Count) {
        $text = "Impactful-Action Gate: $($reasons -join '; '). This changes or removes cloud resources; it runs only with explicit human approval."
        [ordered]@{ hookSpecificOutput = [ordered]@{ hookEventName = 'PreToolUse'; permissionDecision = 'ask'; permissionDecisionReason = $text } } |
            ConvertTo-Json -Depth 5 -Compress
    }
    exit 0
}
catch {
    # A broken check must not silently allow an impactful command: ask instead.
    $text = "hve-action-gate could not check this command: $($_.Exception.Message)"
    [ordered]@{ hookSpecificOutput = [ordered]@{ hookEventName = 'PreToolUse'; permissionDecision = 'ask'; permissionDecisionReason = $text } } |
        ConvertTo-Json -Depth 5 -Compress
}
