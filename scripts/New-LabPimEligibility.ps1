#Requires -Version 7.2
<#
.SYNOPSIS
Makes a lab IT user eligible (not permanently active) for a directory role through PIM.
.NOTES
Requires Entra ID P2 or Entra ID Governance. Review the role's activation settings
(MFA, justification, maximum duration) in PIM before testing activation.
.EXAMPLE
./scripts/New-LabPimEligibility.ps1 -UserPrincipalName elena.vidal@yourlab.onmicrosoft.com -RoleName 'Security Reader' -Days 14 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][string]$UserPrincipalName,
    [ValidateSet('Security Reader', 'Reports Reader', 'User Administrator')][string]$RoleName = 'Security Reader',
    [ValidateRange(1, 30)][int]$Days = 14
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'RoleManagement.ReadWrite.Directory', 'User.Read.All'

$user = Get-LabUser $UserPrincipalName
if ($user.Department -ne 'IT') { throw 'Only IT users can be eligible for directory roles.' }
$role = @(Get-MgRoleManagementDirectoryRoleDefinition -Filter "displayName eq '$RoleName'")
if ($role.Count -ne 1) { throw "Role '$RoleName' not found." }

if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Eligible for $RoleName during $Days days")) {
    $request = New-MgRoleManagementDirectoryRoleEligibilityScheduleRequest -BodyParameter @{
        action = 'adminAssign'; justification = 'entra-identity-lab: just-in-time admin test'
        principalId = $user.Id; roleDefinitionId = $role[0].Id; directoryScopeId = '/'
        scheduleInfo = @{ startDateTime = [datetime]::UtcNow.ToString('o'); expiration = @{ type = 'afterDuration'; duration = "P${Days}D" } }
    }
    Write-LabLog -Action 'PimEligible' -Target $UserPrincipalName -Result "$($request.Status)" -Detail "role=$RoleName; days=$Days"
    [pscustomobject]@{ User = $UserPrincipalName; Role = $RoleName; Days = $Days; Status = $request.Status }
}
