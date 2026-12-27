Set-StrictMode -Version Latest

$script:RepoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$script:CompanyName = 'Contoso Lab'
$script:RunId = [guid]::NewGuid().ToString('N').Substring(0, 8)

function Get-LabConfig {
    [CmdletBinding()] param()
    $path = if ($env:LAB_CONFIG) { $env:LAB_CONFIG } else { Join-Path $script:RepoRoot 'lab.config.json' }
    if (-not (Test-Path $path)) { throw "Missing $path. Copy lab.config.example.json and fill it in." }
    $config = Get-Content $path -Raw | ConvertFrom-Json
    foreach ($key in 'TenantId', 'DomainName', 'BreakGlassUpn') {
        if (-not $config.PSObject.Properties[$key] -or -not $config.$key) { throw "lab.config.json: '$key' is required." }
    }
    if ($config.TenantId -eq [guid]::Empty.ToString()) { throw 'lab.config.json still has the example TenantId.' }
    $config
}

function Assert-LabContext {
    # Safety gate: every script calls this first. It stops the run unless the
    # signed-in tenant is the lab tenant, so a stray session cannot touch another one.
    [CmdletBinding()] param([string[]]$Scopes = @())
    $config = Get-LabConfig
    $context = Get-MgContext
    if (-not $context) {
        throw "Not connected. Run: Connect-MgGraph -TenantId $($config.TenantId) -Scopes '$($Scopes -join "','")'"
    }
    if ($context.TenantId -ne $config.TenantId) {
        throw "Connected to tenant $($context.TenantId), but the lab tenant is $($config.TenantId). Nothing was changed."
    }
    $missing = @($Scopes | Where-Object { $_ -notin $context.Scopes })
    if ($missing.Count) { throw "Missing Graph scopes: $($missing -join ', '). Reconnect with -Scopes." }
    $config
}

function Write-LabLog {
    # One JSON object per line. Never pass passwords or tokens here.
    [CmdletBinding()] param(
        [Parameter(Mandatory)][string]$Action,
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][string]$Result,
        [string]$Detail = ''
    )
    $dir = if ($env:LAB_LOG_DIR) { $env:LAB_LOG_DIR } else { Join-Path $script:RepoRoot 'logs' }
    if (-not (Test-Path $dir)) { $null = New-Item $dir -ItemType Directory -Force -WhatIf:$false -Confirm:$false }
    $file = Join-Path $dir ("lab-{0:yyyyMMdd}.jsonl" -f [datetime]::UtcNow)
    [ordered]@{
        timeUtc = [datetime]::UtcNow.ToString('o'); runId = $script:RunId
        action = $Action; target = $Target; result = $Result; detail = $Detail
    } | ConvertTo-Json -Compress | Add-Content -Path $file -Encoding utf8 -WhatIf:$false -Confirm:$false
}

function Invoke-LabRetry {
    # New objects take a few seconds to replicate in Entra ID, so an immediate
    # follow-up call can return 404. Only that case is retried.
    [CmdletBinding()] param([Parameter(Mandatory)][scriptblock]$ScriptBlock, [int]$MaxAttempts = 5, [int]$DelaySeconds = 2)
    for ($i = 1; ; $i++) {
        try { return & $ScriptBlock }
        catch {
            if ($i -ge $MaxAttempts -or "$_" -notmatch 'Request_ResourceNotFound|does not exist|NotFound') { throw }
            Start-Sleep -Seconds ($DelaySeconds * $i)
        }
    }
}

function Get-LabAccessMap {
    [CmdletBinding()] param()
    Get-Content (Join-Path $script:RepoRoot 'data/access-map.json') -Raw | ConvertFrom-Json
}

function Get-LabManagedGroupName {
    # Every group the lab scripts are allowed to manage.
    [CmdletBinding()] param()
    $map = Get-LabAccessMap
    @($map.Baseline) + @($map.Departments.PSObject.Properties | ForEach-Object { $_.Value }) | Sort-Object -Unique
}

function Get-LabTargetGroupName {
    [CmdletBinding()] param([Parameter(Mandatory)][string]$Department)
    $map = Get-LabAccessMap
    if (-not $map.Departments.PSObject.Properties[$Department]) { throw "Unknown department '$Department'." }
    @($map.Baseline) + @($map.Departments.$Department)
}

function Get-LabGroupIndex {
    # displayName -> id. Entra ID allows duplicate group names, so duplicates are an error.
    [CmdletBinding()] param()
    $index = @{}
    foreach ($name in Get-LabManagedGroupName) {
        $found = @(Get-MgGroup -Filter "displayName eq '$name'" -Property Id, DisplayName)
        if ($found.Count -gt 1) { throw "Group name '$name' is duplicated in the tenant. Resolve it by hand first." }
        if ($found.Count -eq 1) { $index[$name] = $found[0].Id }
    }
    $index
}

function Get-LabUser {
    # Returns a user only if it belongs to the lab. Break-glass and real admins never qualify.
    [CmdletBinding()] param([Parameter(Mandatory)][string]$UserPrincipalName)
    $config = Get-LabConfig
    if ($UserPrincipalName -eq $config.BreakGlassUpn) { throw 'Refusing to act on the break-glass account.' }
    $escaped = $UserPrincipalName.Replace("'", "''")
    $user = @(Get-MgUser -Filter "userPrincipalName eq '$escaped'" -Property Id, UserPrincipalName, DisplayName, EmployeeId, CompanyName, Department, JobTitle, AccountEnabled)
    if (-not $user.Count) { throw "User '$UserPrincipalName' not found." }
    if ($user[0].CompanyName -ne $script:CompanyName -or $user[0].EmployeeId -notlike 'LAB-*') {
        throw "'$UserPrincipalName' is not a lab-managed user. Nothing was changed."
    }
    $user[0]
}

function New-LabPassword {
    [CmdletBinding()] param([int]$Length = 24)
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789', '!#%*+-=?@_'
    $all = -join $sets
    $chars = @($sets | ForEach-Object { $_[[Security.Cryptography.RandomNumberGenerator]::GetInt32($_.Length)] })
    while ($chars.Count -lt $Length) { $chars += $all[[Security.Cryptography.RandomNumberGenerator]::GetInt32($all.Length)] }
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = [Security.Cryptography.RandomNumberGenerator]::GetInt32($i + 1)
        $chars[$i], $chars[$j] = $chars[$j], $chars[$i]
    }
    -join $chars
}

function Get-LabCompanyName { $script:CompanyName }

Export-ModuleMember -Function *-Lab*
