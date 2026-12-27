#Requires -Version 7.2
<#
.SYNOPSIS
Turns one lab policy on, off, or back to report-only. Always asks for confirmation.
.DESCRIPTION
Before enabling, test the break-glass sign-in and review the report-only results.
Enabling is refused if the live policy does not exclude the break-glass account.
.EXAMPLE
./scripts/Set-LabConditionalAccessState.ps1 -DisplayName 'CA002 - Block legacy authentication' -State enabled
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][string]$DisplayName,
    [Parameter(Mandatory)][ValidateSet('enabled', 'disabled', 'enabledForReportingButNotEnforced')][string]$State
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$config = Assert-LabContext -Scopes 'Policy.Read.All', 'Policy.ReadWrite.ConditionalAccess', 'Application.Read.All', 'User.Read.All'

$policy = @(Get-MgIdentityConditionalAccessPolicy -All | Where-Object DisplayName -eq $DisplayName)
if ($policy.Count -ne 1) { throw "Expected one policy named '$DisplayName', found $($policy.Count)." }
if ($State -eq 'enabled') {
    $breakGlass = @(Get-MgUser -Filter "userPrincipalName eq '$($config.BreakGlassUpn)'" -Property Id, AccountEnabled)
    if ($breakGlass.Count -ne 1 -or -not $breakGlass[0].AccountEnabled) { throw 'Break-glass account not found or disabled.' }
    if ($breakGlass[0].Id -notin @($policy[0].Conditions.Users.ExcludeUsers)) { throw 'The live policy does not exclude the break-glass account.' }
}
if ($PSCmdlet.ShouldProcess($DisplayName, "Change state from $($policy[0].State) to $State")) {
    Update-MgIdentityConditionalAccessPolicy -ConditionalAccessPolicyId $policy[0].Id -State $State
    Write-LabLog -Action 'SetCAState' -Target $DisplayName -Result $State -Detail "previous=$($policy[0].State)"
    [pscustomobject]@{ Policy = $DisplayName; Previous = $policy[0].State; Current = $State }
}
