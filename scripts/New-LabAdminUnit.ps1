#Requires -Version 7.2
<#
.SYNOPSIS
Delegates Helpdesk Administrator over non-IT staff through an administrative unit.
.NOTES
The scoped administrator needs an Entra ID P1 or P2 license, so run this in Phase 3
after starting the trial. Members only need Entra ID Free.
.EXAMPLE
./scripts/New-LabAdminUnit.ps1 -HelpdeskUpn celia.navarro@yourlab.onmicrosoft.com -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$HelpdeskUpn, [string]$Name = 'LAB-AU-BusinessUsers')
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'AdministrativeUnit.ReadWrite.All', 'RoleManagement.ReadWrite.Directory', 'User.Read.All'

$helpdesk = Get-LabUser $HelpdeskUpn
if ($helpdesk.Department -ne 'IT') { throw 'The delegated administrator must be in IT.' }
$role = @(Get-MgRoleManagementDirectoryRoleDefinition -Filter "displayName eq 'Helpdesk Administrator'")
if ($role.Count -ne 1) { throw 'Helpdesk Administrator role definition not found.' }

$unit = @(Get-MgDirectoryAdministrativeUnit -Filter "displayName eq '$Name'")
if (-not $unit.Count) {
    if (-not $PSCmdlet.ShouldProcess($Name, 'Create administrative unit, add non-IT users, assign scoped Helpdesk Administrator')) { return }
    $unit = @(New-MgDirectoryAdministrativeUnit -DisplayName $Name -Description 'Business users delegated to the service desk')
    Write-LabLog -Action 'NewAdminUnit' -Target $Name -Result 'Created'
}
$unitId = $unit[0].Id

$members = @(Invoke-LabRetry { Get-MgDirectoryAdministrativeUnitMember -AdministrativeUnitId $unitId -All } | ForEach-Object Id)
$staff = @(Get-MgUser -Filter "startsWith(employeeId,'LAB-')" -All -Property Id, UserPrincipalName, Department, CompanyName |
        Where-Object { $_.CompanyName -eq (Get-LabCompanyName) -and $_.Department -ne 'IT' })
$added = 0
foreach ($person in $staff | Where-Object Id -NotIn $members) {
    if ($PSCmdlet.ShouldProcess($person.UserPrincipalName, "Add to $Name")) {
        Invoke-LabRetry { New-MgDirectoryAdministrativeUnitMemberByRef -AdministrativeUnitId $unitId -BodyParameter @{ '@odata.id' = "https://graph.microsoft.com/v1.0/users/$($person.Id)" } }
        $added++
    }
}

$scope = "/administrativeUnits/$unitId"
$existing = @(Get-MgRoleManagementDirectoryRoleAssignment -Filter "principalId eq '$($helpdesk.Id)'" |
        Where-Object { $_.RoleDefinitionId -eq $role[0].Id -and $_.DirectoryScopeId -eq $scope })
$assignment = 'Exists'
if (-not $existing.Count -and $PSCmdlet.ShouldProcess($HelpdeskUpn, "Assign Helpdesk Administrator scoped to $Name")) {
    $null = Invoke-LabRetry { New-MgRoleManagementDirectoryRoleAssignment -PrincipalId $helpdesk.Id -RoleDefinitionId $role[0].Id -DirectoryScopeId $scope }
    $assignment = 'Created'
}
Write-LabLog -Action 'AdminUnit' -Target $Name -Result 'OK' -Detail "added=$added; assignment=$assignment"
[pscustomobject]@{ AdministrativeUnit = $Name; MembersAdded = $added; TotalStaff = $staff.Count; ScopedAssignment = $assignment }
