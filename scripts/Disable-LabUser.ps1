#Requires -Version 7.2
<#
.SYNOPSIS
Leaver: blocks sign-in, revokes sessions, removes group memberships, records evidence.
.DESCRIPTION
Order matters: block first, then revoke, then clean up. If a later step fails the
user is already locked out. Each step is attempted and reported on its own.
The account is not deleted. Access tokens already issued can stay valid until they
expire (about an hour by default), unless the app supports continuous access evaluation.
.EXAMPLE
./scripts/Disable-LabUser.ps1 -UserPrincipalName yago.trejo@yourlab.onmicrosoft.com
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param([Parameter(Mandatory)][string]$UserPrincipalName)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'User.ReadWrite.All', 'Group.ReadWrite.All'

$user = Get-LabUser $UserPrincipalName
$memberships = @(Get-MgUserMemberOf -UserId $user.Id -All)
$groupsOnly = @($memberships | Where-Object { $_.AdditionalProperties['@odata.type'] -eq '#microsoft.graph.group' })
$other = @($memberships | Where-Object { $_.AdditionalProperties['@odata.type'] -ne '#microsoft.graph.group' })

if (-not $PSCmdlet.ShouldProcess($UserPrincipalName, "Block sign-in, revoke sessions, remove $($groupsOnly.Count) group(s)")) {
    Write-LabLog -Action 'Leaver' -Target $UserPrincipalName -Result 'WhatIf'
    return
}

$clock = [Diagnostics.Stopwatch]::StartNew()
$steps = [Collections.Generic.List[object]]::new()
function Invoke-Step([string]$Name, [scriptblock]$Action) {
    $outcome = 'OK'; $detail = ''
    try { $null = & $Action } catch { $outcome = 'Failed'; $detail = "$_" }
    $steps.Add([pscustomobject]@{ Step = $Name; Result = $outcome; Detail = $detail })
    Write-LabLog -Action "Leaver:$Name" -Target $UserPrincipalName -Result $outcome -Detail $detail
}

Invoke-Step 'BlockSignIn' { Update-MgUser -UserId $user.Id -AccountEnabled:$false }
Invoke-Step 'RevokeSessions' { Revoke-MgUserSignInSession -UserId $user.Id }
foreach ($group in $groupsOnly) {
    Invoke-Step "RemoveGroup:$($group.AdditionalProperties['displayName'])" { Remove-MgGroupMemberByRef -GroupId $group.Id -DirectoryObjectId $user.Id }
}
$clock.Stop()

$failed = @($steps | Where-Object Result -eq 'Failed')
$result = if ($failed.Count) { 'CompletedWithErrors' } else { 'Completed' }
Write-LabLog -Action 'Leaver' -Target $UserPrincipalName -Result $result -Detail "seconds=$([math]::Round($clock.Elapsed.TotalSeconds, 1))"
if ($failed.Count) { Write-Warning "$($failed.Count) step(s) failed. Review them below." }
if ($other.Count) { Write-Warning "$($other.Count) non-group membership(s), such as directory roles or administrative units, need manual review." }
[pscustomobject]@{ User = $UserPrincipalName; Result = $result; Seconds = [math]::Round($clock.Elapsed.TotalSeconds, 1); Steps = $steps }
