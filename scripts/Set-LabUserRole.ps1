#Requires -Version 7.2
<#
.SYNOPSIS
Mover: changes a user's department and swaps their birthright groups.
.DESCRIPTION
Old access is removed before new access is added, so the user never holds both.
Groups outside data/access-map.json are left alone and reported for review.
.EXAMPLE
./scripts/Set-LabUserRole.ps1 -UserPrincipalName irene.bastida@yourlab.onmicrosoft.com -Department HR -JobTitle 'HR Generalist' -WhatIf
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory)][string]$UserPrincipalName,
    [Parameter(Mandatory)][string]$Department,
    [Parameter(Mandatory)][string]$JobTitle
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'User.ReadWrite.All', 'Group.ReadWrite.All'

$target = Get-LabTargetGroupName $Department
$user = Get-LabUser $UserPrincipalName
if (-not $user.AccountEnabled) { throw "'$UserPrincipalName' is disabled. A mover must be an active user." }
$groups = Get-LabGroupIndex
$missing = @($target | Where-Object { -not $groups.ContainsKey($_) })
if ($missing.Count) { throw "Run New-LabGroup.ps1 first. Missing: $($missing -join ', ')" }

$current = @(Get-MgUserMemberOf -UserId $user.Id -All | ForEach-Object Id)
$remove = @($groups.Keys | Where-Object { $groups[$_] -in $current -and $_ -notin $target } | Sort-Object)
$add = @($target | Where-Object { $groups[$_] -notin $current })
$unmanaged = @($current | Where-Object { $_ -notin $groups.Values })
$attributes = $user.Department -ne $Department -or $user.JobTitle -ne $JobTitle

$result = 'Unchanged'
if ($remove.Count -or $add.Count -or $attributes) {
    $result = 'WhatIf'
    if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Move $($user.Department) -> $Department; remove [$($remove -join ', ')]; add [$($add -join ', ')]")) {
        try {
            foreach ($name in $remove) { Remove-MgGroupMemberByRef -GroupId $groups[$name] -DirectoryObjectId $user.Id }
            if ($attributes) { Update-MgUser -UserId $user.Id -Department $Department -JobTitle $JobTitle }
            foreach ($name in $add) { New-MgGroupMember -GroupId $groups[$name] -DirectoryObjectId $user.Id }
            $result = 'Moved'
        }
        catch {
            # Partial moves are repaired by running the same command again.
            Write-LabLog -Action 'Mover' -Target $UserPrincipalName -Result 'Error' -Detail "$_"
            throw
        }
    }
}
Write-LabLog -Action 'Mover' -Target $UserPrincipalName -Result $result -Detail "from=$($user.Department); to=$Department; removed=$($remove -join ','); added=$($add -join ','); unmanaged=$($unmanaged.Count)"
[pscustomobject]@{
    User = $UserPrincipalName; Result = $result; From = $user.Department; To = $Department
    Removed = $remove -join ', '; Added = $add -join ', '; UnmanagedToReview = $unmanaged -join ', '
}
