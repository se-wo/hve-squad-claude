# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.4

<#
.SYNOPSIS
    JSON reading that keeps ISO timestamps as strings on every PowerShell the plugin
    supports.
.DESCRIPTION
    Some upstream scripts call `ConvertFrom-Json -DateKind String`, a parameter that
    only exists from PowerShell 7.5. On 7.4 that call fails, and plain ConvertFrom-Json
    would turn timestamps into culture-formatted DateTime values. The build points
    those calls here: on 7.5+ this is exactly the upstream call, on 7.4 the text is
    parsed with System.Text.Json into the same shape (OrderedHashtable, object
    arrays, Int64/Double numbers, strings left as written).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:DateKindSupported = (Get-Command -Name ConvertFrom-Json -CommandType Cmdlet).Parameters.ContainsKey('DateKind')

function ConvertFrom-SquadClaudeJsonElement {
    param([Parameter(Mandatory)][Text.Json.JsonElement]$Element)

    switch ($Element.ValueKind) {
        ([Text.Json.JsonValueKind]::Object) {
            $value = [Management.Automation.OrderedHashtable]::new()
            foreach ($property in $Element.EnumerateObject()) {
                # Like ConvertFrom-Json -AsHashtable: case-sensitive keys, a repeated key's last value wins.
                $value[$property.Name] = ConvertFrom-SquadClaudeJsonElement -Element $property.Value
            }
            return $value
        }
        ([Text.Json.JsonValueKind]::Array) {
            $items = [Collections.Generic.List[object]]::new()
            foreach ($item in $Element.EnumerateArray()) { $items.Add((ConvertFrom-SquadClaudeJsonElement -Element $item)) }
            return , $items.ToArray()
        }
        ([Text.Json.JsonValueKind]::String) { return $Element.GetString() }
        ([Text.Json.JsonValueKind]::Number) {
            [long]$integer = 0
            if ($Element.TryGetInt64([ref]$integer)) { return $integer }
            return $Element.GetDouble()
        }
        ([Text.Json.JsonValueKind]::True) { return $true }
        ([Text.Json.JsonValueKind]::False) { return $false }
        default { return $null }
    }
}

function ConvertFrom-SquadClaudeJson {
    <#
    .SYNOPSIS
        Same as `ConvertFrom-Json -AsHashtable -Depth <n> -DateKind String`, also on PowerShell 7.4.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)][AllowEmptyString()][string]$InputObject,
        [ValidateRange(1, 1024)][int]$Depth = 1024
    )

    process {
        if ($script:DateKindSupported) {
            return $InputObject | ConvertFrom-Json -AsHashtable -Depth $Depth -DateKind String
        }
        $options = [Text.Json.JsonDocumentOptions]::new()
        $options.MaxDepth = $Depth
        $document = [Text.Json.JsonDocument]::Parse($InputObject, $options)
        try { return (ConvertFrom-SquadClaudeJsonElement -Element $document.RootElement) }
        finally { $document.Dispose() }
    }
}

Export-ModuleMember -Function ConvertFrom-SquadClaudeJson
