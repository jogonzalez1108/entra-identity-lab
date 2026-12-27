#Requires -Version 7.2
<#
.SYNOPSIS
Joiner: creates users from a CSV and assigns birthright groups. Safe to run again.
.DESCRIPTION
The whole CSV is validated before the first write. EmployeeId is the matching key.
For users that already exist the script only adds missing groups. It never
re-enables a disabled account and never reverts a department change; it reports both.
Initial passwords are random, must be changed at first sign-in, and are never shown
or logged. Reset the password in the portal when you want to sign in as a test user.
.EXAMPLE
./scripts/New-LabUser.ps1 -Path ./data/users.csv -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$Path = (Join-Path $PSScriptRoot '../data/users.csv'))
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$config = Assert-LabContext -Scopes 'User.ReadWrite.All', 'Group.ReadWrite.All'

function ConvertTo-UpnPart([string]$Text) {
    $plain = -join ($Text.Normalize('FormD').ToCharArray() |
            Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })
    ($plain -replace '[^A-Za-z0-9-]', '').ToLower()
}

# --- Validate everything first
$rows = @(Import-Csv $Path)
$problems = [Collections.Generic.List[string]]::new()
$departments = (Get-LabAccessMap).Departments.PSObject.Properties.Name
$required = 'EmployeeId', 'GivenName', 'Surname', 'Department', 'JobTitle', 'UsageLocation'
if (-not $rows.Count) { throw 'The CSV has no rows.' }
$absent = @($required | Where-Object { $_ -notin $rows[0].PSObject.Properties.Name })
if ($absent.Count) { throw "Missing CSV columns: $($absent -join ', ')" }

$people = foreach ($row in $rows) {
    foreach ($column in $required) { if (-not "$($row.$column)".Trim()) { $problems.Add("$($row.EmployeeId): '$column' is empty") } }
    if ($row.EmployeeId -notmatch '^LAB-\d{4}$') { $problems.Add("$($row.EmployeeId): EmployeeId must look like LAB-0001") }
    if ($row.Department -notin $departments) { $problems.Add("$($row.EmployeeId): unknown department '$($row.Department)'") }
    if ($row.UsageLocation -notmatch '^[A-Z]{2}$') { $problems.Add("$($row.EmployeeId): UsageLocation must be two letters") }
    $nick = '{0}.{1}' -f (ConvertTo-UpnPart $row.GivenName), (ConvertTo-UpnPart $row.Surname)
    [pscustomobject]@{ Row = $row; Nick = $nick; Upn = "$nick@$($config.DomainName)" }
}
$people | Group-Object { $_.Row.EmployeeId } | Where-Object Count -gt 1 | ForEach-Object { $problems.Add("Duplicate EmployeeId $($_.Name)") }
$people | Group-Object Upn | Where-Object Count -gt 1 | ForEach-Object { $problems.Add("Duplicate UPN $($_.Name)") }
if ($problems.Count) { throw "CSV rejected, nothing was changed:`n - $($problems -join "`n - ")" }

$groups = Get-LabGroupIndex
$missingGroups = @(Get-LabManagedGroupName | Where-Object { -not $groups.ContainsKey($_) })
if ($missingGroups.Count) { throw "Run New-LabGroup.ps1 first. Missing: $($missingGroups -join ', ')" }

# --- Apply
foreach ($person in $people) {
    $row = $person.Row; $status = 'Unchanged'; $detail = ''; $added = @()
    try {
        $user = @(Get-MgUser -Filter "employeeId eq '$($row.EmployeeId)'" -Property Id, UserPrincipalName, Department, AccountEnabled, CompanyName)
        if ($user.Count -gt 1) { throw 'EmployeeId is duplicated in the tenant.' }

        if (-not $user.Count) {
            if (@(Get-MgUser -Filter "userPrincipalName eq '$($person.Upn)'" -Property Id).Count) { throw 'UPN already used by another account.' }
            if (-not $PSCmdlet.ShouldProcess($person.Upn, "Create user and add to $((Get-LabTargetGroupName $row.Department) -join ', ')")) {
                Write-LabLog -Action 'Joiner' -Target $person.Upn -Result 'WhatIf'
                [pscustomobject]@{ User = $person.Upn; Status = 'WhatIf'; GroupsAdded = ''; Detail = '' }
                continue
            }
            $user = @(New-MgUser -AccountEnabled -DisplayName "$($row.GivenName) $($row.Surname)" -GivenName $row.GivenName -Surname $row.Surname `
                    -UserPrincipalName $person.Upn -MailNickname $person.Nick -EmployeeId $row.EmployeeId -CompanyName (Get-LabCompanyName) `
                    -Department $row.Department -JobTitle $row.JobTitle -UsageLocation $row.UsageLocation `
                    -PasswordProfile @{ Password = (New-LabPassword); ForceChangePasswordNextSignIn = $true })
            $status = 'Created'; $current = @()
        }
        elseif ($user[0].CompanyName -ne (Get-LabCompanyName)) { throw 'EmployeeId belongs to an account outside the lab.' }
        elseif (-not $user[0].AccountEnabled) { $status = 'SkippedDisabled'; $detail = 'Account is disabled. A joiner run never re-enables a leaver.' }
        elseif ($user[0].Department -ne $row.Department) { $status = 'Drift'; $detail = "Directory says '$($user[0].Department)', CSV says '$($row.Department)'. Use Set-LabUserRole.ps1 or fix the CSV." }
        else { $current = @(Get-MgUserMemberOf -UserId $user[0].Id -All | ForEach-Object Id) }

        if ($status -in 'Created', 'Unchanged') {
            foreach ($name in Get-LabTargetGroupName $row.Department) {
                if ($groups[$name] -in $current) { continue }
                if ($PSCmdlet.ShouldProcess($person.Upn, "Add to $name")) {
                    Invoke-LabRetry { New-MgGroupMember -GroupId $groups[$name] -DirectoryObjectId $user[0].Id }
                    $added += $name
                }
            }
            if ($status -eq 'Unchanged' -and $added.Count) { $status = 'GroupsRepaired' }
        }
    }
    catch { $status = 'Error'; $detail = "$_" }
    Write-LabLog -Action 'Joiner' -Target $person.Upn -Result $status -Detail (@($detail, ($added -join ',')) -ne '' -join ' | ')
    [pscustomobject]@{ User = $person.Upn; Status = $status; GroupsAdded = $added -join ', '; Detail = $detail }
}
