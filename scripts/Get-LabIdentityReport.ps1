#Requires -Version 7.2
<#
.SYNOPSIS
Reports lab accounts that are inactive or have no MFA method registered.
.NOTES
signInActivity and the registration report need Entra ID P1 or P2. Without that license the
affected columns say 'NotAvailable' instead of guessing.
.EXAMPLE
./scripts/Get-LabIdentityReport.ps1 -InactiveDays 30 | Format-Table
#>
[CmdletBinding()]
param([ValidateRange(1, 3650)][int]$InactiveDays = 30, [string]$CsvPath)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'User.Read.All', 'AuditLog.Read.All'

$filter = "startsWith(employeeId,'LAB-')"
$fields = 'Id', 'UserPrincipalName', 'Department', 'AccountEnabled', 'CreatedDateTime', 'CompanyName'
$activity = $true
try { $users = @(Get-MgUser -Filter $filter -All -Property ($fields + 'SignInActivity')) }
catch {
    if ("$_" -notmatch 'premium|license|NonPremium') { throw }
    Write-Warning 'Sign-in activity needs Entra ID P1 or P2. Inactivity is not reported.'
    $activity = $false
    $users = @(Get-MgUser -Filter $filter -All -Property $fields)
}
$mfa = @{}; $registration = $true
try { Get-MgReportAuthenticationMethodUserRegistrationDetail -All | ForEach-Object { $mfa[$_.Id] = $_.IsMfaRegistered } }
catch {
    if ("$_" -notmatch 'premium|license|NonPremium') { throw }
    Write-Warning 'The MFA registration report needs Entra ID P1 or P2. MFA status is not reported.'
    $registration = $false
}

$cutoff = [datetime]::UtcNow.AddDays(-$InactiveDays)
$report = foreach ($user in $users | Where-Object CompanyName -eq (Get-LabCompanyName)) {
    $last = if ($activity -and $user.SignInActivity) { $user.SignInActivity.LastSuccessfulSignInDateTime }
    # A never-used account counts as inactive only once it is older than the cutoff.
    $reference = if ($last) { $last } else { $user.CreatedDateTime }
    [pscustomobject]@{
        User           = $user.UserPrincipalName
        Department     = $user.Department
        Enabled        = $user.AccountEnabled
        LastSignIn     = if (-not $activity) { 'NotAvailable' } elseif ($last) { ([datetime]$last).ToString('yyyy-MM-dd') } else { 'Never' }
        Inactive       = if ($activity) { [datetime]$reference -lt $cutoff } else { 'NotAvailable' }
        MfaRegistered  = if (-not $registration) { 'NotAvailable' } elseif ($mfa.ContainsKey($user.Id)) { $mfa[$user.Id] } else { 'NoData' }
    }
}
if ($CsvPath) { $report | Export-Csv $CsvPath -NoTypeInformation -Encoding utf8 }
$report
