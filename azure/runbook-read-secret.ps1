<#
Runs inside Azure Automation (PowerShell 7 runtime). Uses the system-assigned managed
identity to read a Key Vault secret. There is no credential in this file, and the
secret value is never written to the job output.
#>
param([Parameter(Mandatory)][string]$VaultName, [string]$SecretName = 'demo-secret')
$ErrorActionPreference = 'Stop'

$token = Invoke-RestMethod -Method Post -Uri $env:IDENTITY_ENDPOINT -ContentType 'application/x-www-form-urlencoded' `
    -Headers @{ 'X-IDENTITY-HEADER' = $env:IDENTITY_HEADER; Metadata = 'True' } -Body @{ resource = 'https://vault.azure.net' }
$secret = Invoke-RestMethod -Headers @{ Authorization = "Bearer $($token.access_token)" } `
    -Uri "https://$VaultName.vault.azure.net/secrets/${SecretName}?api-version=7.4"

"Read '$SecretName' from '$VaultName' with a managed identity. Length: $($secret.value.Length)"
