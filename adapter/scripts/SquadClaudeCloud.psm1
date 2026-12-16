# Part of the unofficial Claude Code port of HVE Squad (hve-squad-claude), MIT licence.
#Requires -Version 7.4

<#
.SYNOPSIS
    Cloud descriptors: how the port's gates and the plugin's `cloud` MCP server learn
    about a cloud without any cloud being built into the code.
.DESCRIPTION
    A cloud descriptor is a JSON file `<id>.json` in one of these folders, read in this order:

      plugin   <plugin>/clouds/                       (none shipped)
      user     ${CLAUDE_CONFIG_DIR:-~/.claude}/hve-squad/clouds/
      project  <repo>/.claude/hve-squad/clouds/

    A user descriptor replaces a plugin descriptor of the same id. A project descriptor
    may add a cloud but never replace one, and its `mcp` section is ignored: a
    repository can make the gates stricter, but it cannot choose what the plugin starts.

    Descriptors are a port format. They never go into connections.json. A binding for a
    described cloud is an ordinary upstream `generic-mcp` binding whose serverId (and
    target.serverName) is the descriptor id, so Copilot's HVE Squad reads the same file.

    Schema (version 1, closed):

      {
        "schemaVersion": 1,
        "id": "lower-kebab id",
        "displayName": "text",
        "cli": {
          "commands": ["program", ...],
          "readPattern": "regex on the arguments; a match means read, otherwise write",
          "impactfulPattern": "regex on the arguments; a match asks the user first",
          "isolation": {
            "env":   { "NAME": "template" },
            "unset": ["NAME", ...],
            "credentialEnv": "NAME that receives the binding's credential"
          }
        },
        "mcp": {
          "command": "program", "args": ["template", ...],
          "env": { "NAME": "template" },
          "credentialEnv": "NAME",
          "readOnlyToolPattern": "regex on the tool name; a match means read"
        },
        "impactfulPatterns": ["regex on the whole command", ...]
      }

    Templates may use {bindingId}, {bindingDir}, {target.serverName},
    {target.endpointNamespace}, {target.targetScope} and {target.resourceId}.
#>

$script:IdPattern = '^[a-z0-9]+(-[a-z0-9]+)*$'
$script:EnvPattern = '^[A-Za-z_][A-Za-z0-9_]*$'
$script:CommandPattern = '^[A-Za-z0-9][A-Za-z0-9._-]*$'
$script:Placeholders = @('bindingId', 'bindingDir', 'target.serverName', 'target.endpointNamespace', 'target.targetScope', 'target.resourceId')
# Variables a descriptor must not set or clear: they would change how the shell, the
# hooks or Claude Code itself behave rather than how the cloud's tools find their login.
$script:ReservedEnv = '^(PATH|HOME|USERPROFILE|SHELL|PWD|IFS|BASH_ENV|ENV|PS4|LD_.*|DYLD_.*|CLAUDE_.*|HVE_SQUAD_.*|ANTHROPIC_.*)$'

function Get-SquadCloudFolders([string]$RepoRoot) {
    $pluginRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
    $claudeHome = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) '.claude' }
    @(
        [pscustomobject]@{ Source = 'plugin'; Path = Join-Path $pluginRoot 'clouds' }
        [pscustomobject]@{ Source = 'user'; Path = Join-Path $claudeHome 'hve-squad/clouds' }
        if ($RepoRoot) { [pscustomobject]@{ Source = 'project'; Path = Join-Path $RepoRoot '.claude/hve-squad/clouds' } }
    )
}

function Test-SquadCloudRegex([string]$Pattern, [string]$What) {
    try { [void][regex]::new($Pattern); $null } catch { "$What is not a valid regular expression." }
}

function Test-SquadCloudTemplate([string]$Text, [string]$What) {
    foreach ($m in [regex]::Matches($Text, '\{(?<p>[^{}]*)\}')) {
        if ($m.Groups['p'].Value -notin $script:Placeholders) { return "$What uses the unknown placeholder {$($m.Groups['p'].Value)}." }
    }
    $null
}

function Test-SquadCloudKeys($Node, [string[]]$Allowed, [string]$What) {
    foreach ($k in $Node.Keys) { if ($k -cnotin $Allowed) { return "$What has the unknown field '$k'." } }
    $null
}

function Test-SquadCloudEnvMap($Map, [string]$What) {
    if ($Map -isnot [Collections.IDictionary]) { return "$What must be an object." }
    foreach ($k in $Map.Keys) {
        if ($k -cnotmatch $script:EnvPattern -or $k -match $script:ReservedEnv) { return "$What sets '$k', which is not allowed." }
        if ($Map[$k] -isnot [string]) { return "$What.$k must be a string." }
        $e = Test-SquadCloudTemplate $Map[$k] "$What.$k"; if ($e) { return $e }
    }
    $null
}

function Test-SquadCloudEnvName($Name, [string]$What) {
    if ($Name -isnot [string] -or $Name -cnotmatch $script:EnvPattern -or $Name -match $script:ReservedEnv) { return "$What must name an ordinary environment variable." }
    $null
}

<#
.SYNOPSIS
    Validates one parsed descriptor; returns a list of errors (empty when valid).
#>
function Test-SquadCloudDescriptor([Collections.IDictionary]$D, [string]$FileStem) {
    $errors = [Collections.Generic.List[string]]::new()
    $add = { param($e) if ($e) { $errors.Add($e) } }
    & $add (Test-SquadCloudKeys $D @('schemaVersion', 'id', 'displayName', 'cli', 'mcp', 'impactfulPatterns') 'The descriptor')
    if ($D['schemaVersion'] -ne 1) { $errors.Add('schemaVersion must be 1.') }
    if ($D['id'] -isnot [string] -or $D['id'] -cnotmatch $script:IdPattern) { $errors.Add('id must be lower-kebab-case.') }
    elseif ($D['id'] -cne $FileStem) { $errors.Add("id '$($D['id'])' must match the file name '$FileStem.json'.") }
    if ($D.Contains('displayName') -and $D['displayName'] -isnot [string]) { $errors.Add('displayName must be a string.') }
    if ($D.Contains('cli')) {
        $c = $D['cli']
        if ($c -isnot [Collections.IDictionary]) { $errors.Add('cli must be an object.') }
        else {
            & $add (Test-SquadCloudKeys $c @('commands', 'readPattern', 'impactfulPattern', 'isolation') 'cli')
            $cmds = @($c['commands'])
            if (-not $c.Contains('commands') -or $cmds.Count -eq 0) { $errors.Add('cli.commands must list at least one program.') }
            foreach ($n in $cmds) { if ($n -isnot [string] -or $n -cnotmatch $script:CommandPattern) { $errors.Add("cli.commands has the invalid program name '$n'.") } }
            foreach ($k in 'readPattern', 'impactfulPattern') {
                if ($c.Contains($k)) { if ($c[$k] -isnot [string]) { $errors.Add("cli.$k must be a string.") } else { & $add (Test-SquadCloudRegex $c[$k] "cli.$k") } }
            }
            if ($c.Contains('isolation')) {
                $i = $c['isolation']
                if ($i -isnot [Collections.IDictionary]) { $errors.Add('cli.isolation must be an object.') }
                else {
                    & $add (Test-SquadCloudKeys $i @('env', 'unset', 'credentialEnv') 'cli.isolation')
                    if ($i.Contains('env')) { & $add (Test-SquadCloudEnvMap $i['env'] 'cli.isolation.env') }
                    foreach ($n in @($i['unset'] | Where-Object { $null -ne $_ })) { & $add (Test-SquadCloudEnvName $n 'cli.isolation.unset') }
                    if ($i.Contains('credentialEnv')) { & $add (Test-SquadCloudEnvName $i['credentialEnv'] 'cli.isolation.credentialEnv') }
                }
            }
        }
    }
    if ($D.Contains('mcp')) {
        $m = $D['mcp']
        if ($m -isnot [Collections.IDictionary]) { $errors.Add('mcp must be an object.') }
        else {
            & $add (Test-SquadCloudKeys $m @('command', 'args', 'env', 'credentialEnv', 'readOnlyToolPattern') 'mcp')
            if ($m['command'] -isnot [string] -or -not $m['command'].Trim()) { $errors.Add('mcp.command must name a program.') }
            elseif ($m['command'] -match '\{') { $errors.Add('mcp.command must not use placeholders.') }
            foreach ($a in @($m['args'] | Where-Object { $null -ne $_ })) {
                if ($a -isnot [string]) { $errors.Add('mcp.args must be strings.') } else { & $add (Test-SquadCloudTemplate $a 'mcp.args') }
            }
            if ($m.Contains('env')) { & $add (Test-SquadCloudEnvMap $m['env'] 'mcp.env') }
            if ($m.Contains('credentialEnv')) { & $add (Test-SquadCloudEnvName $m['credentialEnv'] 'mcp.credentialEnv') }
            if ($m.Contains('readOnlyToolPattern')) {
                if ($m['readOnlyToolPattern'] -isnot [string]) { $errors.Add('mcp.readOnlyToolPattern must be a string.') }
                else { & $add (Test-SquadCloudRegex $m['readOnlyToolPattern'] 'mcp.readOnlyToolPattern') }
            }
        }
    }
    foreach ($p in @($D['impactfulPatterns'] | Where-Object { $null -ne $_ })) {
        if ($p -isnot [string]) { $errors.Add('impactfulPatterns must be strings.') } else { & $add (Test-SquadCloudRegex $p 'impactfulPatterns') }
    }
    $errors.ToArray()
}

<#
.SYNOPSIS
    Loads every valid descriptor. Invalid files are skipped and reported in .Errors,
    so one broken file never switches the gates off for the other clouds.
#>
function Get-SquadCloudDescriptors([string]$RepoRoot) {
    $byId = [ordered]@{}
    $problems = [Collections.Generic.List[string]]::new()
    foreach ($folder in (Get-SquadCloudFolders $RepoRoot)) {
        if (-not (Test-Path -LiteralPath $folder.Path -PathType Container)) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $folder.Path -File -Filter '*.json' | Sort-Object Name)) {
            $stem = [IO.Path]::GetFileNameWithoutExtension($f.Name)
            try { $d = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json -AsHashtable -Depth 10 }
            catch { $problems.Add("$($f.FullName): not valid JSON."); continue }
            if ($d -isnot [Collections.IDictionary]) { $problems.Add("$($f.FullName): not a JSON object."); continue }
            $errs = @(Test-SquadCloudDescriptor $d $stem)
            if ($errs.Count) { $problems.Add("$($f.FullName): $($errs -join ' ')"); continue }
            if ($folder.Source -eq 'project') {
                if ($byId.Contains($stem)) { $problems.Add("$($f.FullName): cloud '$stem' is already defined by the $($byId[$stem].Source); a project descriptor cannot replace it."); continue }
                $d.Remove('mcp')
            }
            $byId[$stem] = [pscustomobject]@{ Id = $stem; Source = $folder.Source; Path = $f.FullName; Descriptor = $d }
        }
    }
    [pscustomobject]@{ Clouds = @($byId.Values); Errors = $problems.ToArray() }
}

function Get-SquadCloudBindingDir($Snapshot) {
    $root = if ($env:HVE_SQUAD_CLI_ROOT) { $env:HVE_SQUAD_CLI_ROOT } else {
        $state = if ($env:XDG_STATE_HOME) { $env:XDG_STATE_HOME } elseif ($IsWindows) { $env:LOCALAPPDATA } else { Join-Path $HOME '.local/state' }
        Join-Path $state 'hve-squad/cli'
    }
    Join-Path $root ("{0}-{1}" -f $Snapshot.bindingId, ([string]$Snapshot.targetFingerprint -replace '^sha256:', '').Substring(0, 12))
}

function Expand-SquadCloudTemplate([string]$Text, $Snapshot) {
    $values = @{
        'bindingId' = [string]$Snapshot.bindingId
        'bindingDir' = Get-SquadCloudBindingDir $Snapshot
    }
    foreach ($k in 'serverName', 'endpointNamespace', 'targetScope', 'resourceId') {
        $values["target.$k"] = if ($Snapshot.target -is [Collections.IDictionary]) { [string]$Snapshot.target[$k] }
        elseif ($Snapshot.target.PSObject.Properties[$k]) { [string]$Snapshot.target.$k } else { '' }
    }
    [regex]::Replace($Text, '\{(?<p>[^{}]*)\}', { param($m) $values[$m.Groups['p'].Value] })
}

function Get-SquadCloudCredentialVariable($Snapshot) {
    $var = ([string]$Snapshot.authRef) -replace '^(?i)env:', ''
    if ($var -cnotmatch $script:EnvPattern) { throw "authRef '$($Snapshot.authRef)' is not an env:<name> reference." }
    $var
}

<#
.SYNOPSIS
    The argument text that follows each use of Program in a shell command.
#>
function Get-SquadCloudCommandSegments([string]$Command, [string]$Program) {
    $p = [regex]::Escape($Program)
    @([regex]::Matches($Command, "(?:^|[;&|(``]|\`$\(|\bsudo\s+|\benv\s+|\bexec\s+|\btime\s+|\bxargs\s+)\s*(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)*$p(?=\s|$)(?<rest>[^;&|)``]*)") |
        ForEach-Object { $_.Groups['rest'].Value.Trim() })
}

<#
.SYNOPSIS
    Shell prefix that points the cloud's CLI at the binding's own folder and credential.
#>
function Get-SquadCloudCliPrefix($Cloud, $Snapshot) {
    $q = { param($v) "'" + ([string]$v -replace "'", "'\''") + "'" }
    $iso = $Cloud.Descriptor['cli']['isolation']
    if ($null -eq $iso) { return '' }
    $parts = [Collections.Generic.List[string]]::new()
    $unset = @($iso['unset'] | Where-Object { $_ })
    if ($iso['credentialEnv']) { $unset += $iso['credentialEnv'] }
    if ($unset.Count) { $parts.Add("unset $(@($unset | Select-Object -Unique) -join ' '); ") }
    $env = $iso['env']
    if ($env -and $env.Count) {
        $assign = foreach ($k in $env.Keys) { "$k=$(& $q (Expand-SquadCloudTemplate $env[$k] $Snapshot))" }
        $parts.Add("export $($assign -join ' '); ")
    }
    if ($iso['credentialEnv']) {
        $var = Get-SquadCloudCredentialVariable $Snapshot
        $parts.Add("if [ -n `"`${$var`:-}`" ]; then export $($iso['credentialEnv'])=`"`$$var`"; fi; ")
    }
    $parts -join ''
}

<#
.SYNOPSIS
    Reasons why a shell command is impactful under the described clouds and the
    cloud-neutral IaC rules the upstream gate lacks (terraform destroy, OpenTofu).
#>
function Get-SquadCloudImpactfulReasons([string]$Command, $Clouds) {
    $reasons = [Collections.Generic.List[string]]::new()
    $builtIn = [ordered]@{
        'terraform destroy' = '(?:^|[;&|(`\s])terraform\s+(?:-chdir=\S+\s+)?destroy\b'
        'tofu apply/destroy' = '(?:^|[;&|(`\s])tofu\s+(?:-chdir=\S+\s+)?(?:apply|destroy)\b'
    }
    foreach ($k in $builtIn.Keys) { if ($Command -match $builtIn[$k]) { $reasons.Add($k) } }
    foreach ($c in $Clouds) {
        $d = $c.Descriptor
        if ($d['cli'] -and $d['cli']['impactfulPattern']) {
            foreach ($prog in @($d['cli']['commands'])) {
                foreach ($seg in (Get-SquadCloudCommandSegments $Command $prog)) {
                    if ($seg -match $d['cli']['impactfulPattern']) { $reasons.Add("$prog $seg".Trim()); break }
                }
            }
        }
        foreach ($p in @($d['impactfulPatterns'] | Where-Object { $_ })) {
            if ($Command -match $p) { $reasons.Add("$($c.Id): $p") }
        }
    }
    @($reasons | Select-Object -Unique)
}

Export-ModuleMember -Function Get-SquadCloudDescriptors, Test-SquadCloudDescriptor, Get-SquadCloudBindingDir,
    Expand-SquadCloudTemplate, Get-SquadCloudCredentialVariable, Get-SquadCloudCommandSegments,
    Get-SquadCloudCliPrefix, Get-SquadCloudImpactfulReasons
