#Requires -Version 7.2
<#
.SYNOPSIS
Creates the policies in /policies, always in report-only mode. Existing policies are skipped.
.DESCRIPTION
Stops if a template is not report-only or does not exclude the break-glass account.
Requires Entra ID P1 or P2.
.EXAMPLE
./scripts/Import-LabConditionalAccess.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$PolicyPath = (Join-Path $PSScriptRoot '../policies'))
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$config = Assert-LabContext -Scopes 'Policy.Read.All', 'Policy.ReadWrite.ConditionalAccess', 'Application.Read.All', 'User.Read.All'

$breakGlass = @(Get-MgUser -Filter "userPrincipalName eq '$($config.BreakGlassUpn)'" -Property Id, AccountEnabled)
if ($breakGlass.Count -ne 1 -or -not $breakGlass[0].AccountEnabled) { throw 'Break-glass account not found or disabled. No policy was created.' }

# Validate every template before creating any policy.
$policies = foreach ($file in Get-ChildItem $PolicyPath -Filter 'CA*.json' | Sort-Object Name) {
    $policy = (Get-Content $file -Raw).Replace('{{BREAK_GLASS_ID}}', $breakGlass[0].Id) | ConvertFrom-Json -AsHashtable
    if ($policy.state -ne 'enabledForReportingButNotEnforced') { throw "$($file.Name): state must be report-only." }
    if ($breakGlass[0].Id -notin @($policy.conditions.users.excludeUsers)) { throw "$($file.Name): break-glass account is not excluded." }
    $policy
}
$existing = @(Get-MgIdentityConditionalAccessPolicy -All | ForEach-Object DisplayName)
foreach ($policy in $policies) {
    $result = 'Exists'
    if ($policy.displayName -notin $existing) {
        $result = 'WhatIf'
        if ($PSCmdlet.ShouldProcess($policy.displayName, 'Create in report-only mode')) {
            $null = New-MgIdentityConditionalAccessPolicy -BodyParameter $policy
            $result = 'CreatedReportOnly'
        }
    }
    Write-LabLog -Action 'ImportCA' -Target $policy.displayName -Result $result
    [pscustomobject]@{ Policy = $policy.displayName; Result = $result }
}
