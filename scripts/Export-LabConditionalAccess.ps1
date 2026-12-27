#Requires -Version 7.2
<#
.SYNOPSIS
Exports the live CA policies to JSON with tenant-specific IDs replaced.
.DESCRIPTION
Output goes to /exports, which Git ignores. Read each file before copying it to /policies.
Built-in role template IDs are the same in every tenant, so they are kept.
.EXAMPLE
./scripts/Export-LabConditionalAccess.ps1
#>
[CmdletBinding()]
param([string]$OutputPath = (Join-Path $PSScriptRoot '../exports'))
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$config = Assert-LabContext -Scopes 'Policy.Read.All', 'User.Read.All'

$guid = '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$'
$breakGlass = @(Get-MgUser -Filter "userPrincipalName eq '$($config.BreakGlassUpn)'" -Property Id)
$null = New-Item $OutputPath -ItemType Directory -Force
function Hide-Id($Values, [string]$Label) {
    , @(@($Values) | Where-Object { $_ } | ForEach-Object {
            if ($breakGlass.Count -and $_ -eq $breakGlass[0].Id) { '{{BREAK_GLASS_ID}}' } elseif ($_ -match $guid) { "{{$Label}}" } else { $_ }
        })
}
foreach ($policy in Get-MgIdentityConditionalAccessPolicy -All | Where-Object DisplayName -like 'CA0*') {
    # Built from a fixed list of fields, so nothing unexpected is exported.
    $clean = [ordered]@{
        displayName   = $policy.DisplayName
        state         = $policy.State
        conditions    = [ordered]@{
            clientAppTypes = @($policy.Conditions.ClientAppTypes)
            applications   = [ordered]@{ includeApplications = Hide-Id $policy.Conditions.Applications.IncludeApplications 'APP_ID' }
            users          = [ordered]@{
                includeUsers  = Hide-Id $policy.Conditions.Users.IncludeUsers 'USER_ID'
                includeGroups = Hide-Id $policy.Conditions.Users.IncludeGroups 'GROUP_ID'
                includeRoles  = @($policy.Conditions.Users.IncludeRoles | Where-Object { $_ })
                excludeUsers  = Hide-Id $policy.Conditions.Users.ExcludeUsers 'USER_ID'
                excludeGroups = Hide-Id $policy.Conditions.Users.ExcludeGroups 'GROUP_ID'
            }
        }
        grantControls = [ordered]@{ operator = $policy.GrantControls.Operator; builtInControls = @($policy.GrantControls.BuiltInControls) }
    }
    $file = Join-Path $OutputPath "$(($policy.DisplayName -replace '[^A-Za-z0-9]+', '-').Trim('-')).json"
    $clean | ConvertTo-Json -Depth 10 | Set-Content $file -Encoding utf8
    Get-Item $file
}
