#Requires -Version 7.2
<#
.SYNOPSIS
Creates the security groups listed in data/access-map.json. Safe to run again.
.EXAMPLE
./scripts/New-LabGroup.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)] param()
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Common/LabCommon.psm1') -Force
$null = Assert-LabContext -Scopes 'Group.ReadWrite.All'

$index = Get-LabGroupIndex
foreach ($name in Get-LabManagedGroupName) {
    $result = 'Exists'
    if (-not $index.ContainsKey($name)) {
        $result = 'WhatIf'
        if ($PSCmdlet.ShouldProcess($name, 'Create security group')) {
            $null = New-MgGroup -DisplayName $name -MailEnabled:$false -SecurityEnabled `
                -MailNickname ($name -replace '[^A-Za-z0-9]', '').ToLower() -Description 'Managed by entra-identity-lab'
            $result = 'Created'
        }
    }
    Write-LabLog -Action 'NewGroup' -Target $name -Result $result
    [pscustomobject]@{ Group = $name; Result = $result }
}
