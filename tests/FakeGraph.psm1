# In-memory stand-in for the Microsoft Graph cmdlets the lab uses. It makes no network calls.
# It checks the scripts' logic, not Microsoft's API behavior.
$script:S = $null
function Reset-Fake {
    $script:S = @{ Tenant = '11111111-1111-1111-1111-111111111111'; Users = @{}; Groups = @{}; Members = @{}; Units = @{}; UnitMembers = @{}
        Assignments = @(); Policies = @(); Revoked = @(); Passwords = @(); Writes = 0; Order = @(); Premium = $true; FailRemove = $false; NotFoundOnce = $false; Pim = @() }
}
function Get-Fake { $script:S }
function Add-FakeUser([hashtable]$P) {
    $u = [pscustomobject](@{ Id = [guid]::NewGuid().ToString(); UserPrincipalName = ''; DisplayName = ''; EmployeeId = $null; CompanyName = $null; Department = $null; JobTitle = $null
            AccountEnabled = $true; CreatedDateTime = [datetime]::UtcNow; SignInActivity = $null } + @{})
    foreach ($k in $P.Keys) { $u.$k = $P[$k] }
    $script:S.Users[$u.Id] = $u; $u
}
function Write-Count($Name) { $script:S.Writes++; $script:S.Order += $Name }
function Get-MgContext { [pscustomobject]@{ TenantId = $script:S.Tenant; Scopes = @('User.ReadWrite.All', 'Group.ReadWrite.All', 'User.Read.All', 'AuditLog.Read.All', 'AdministrativeUnit.ReadWrite.All', 'RoleManagement.ReadWrite.Directory', 'Policy.Read.All', 'Policy.ReadWrite.ConditionalAccess', 'Application.Read.All') } }
function Select-ByFilter($Items, [string]$Filter) {
    if (-not $Filter) { return $Items }
    if ($Filter -match "^(\w+) eq '(.*)'$") { $n = $Matches[1]; $v = $Matches[2].Replace("''", "'"); return $Items | Where-Object { $_.$n -eq $v } }
    if ($Filter -match "^startsWith\((\w+),'(.*)'\)$") { $n = $Matches[1]; $v = $Matches[2]; return $Items | Where-Object { "$($_.$n)".StartsWith($v) } }
    throw "Unsupported filter in fake: $Filter"
}
function Get-MgUser { [CmdletBinding()] param([string]$Filter, [string[]]$Property, [switch]$All)
    if ('SignInActivity' -in $Property -and -not $script:S.Premium) { throw 'Neither tenant is B2C or tenant doesn''t have premium license' }
    Select-ByFilter @($script:S.Users.Values) $Filter }
function New-MgUser { [CmdletBinding()] param([switch]$AccountEnabled, $DisplayName, $GivenName, $Surname, $UserPrincipalName, $MailNickname, $EmployeeId, $CompanyName, $Department, $JobTitle, $UsageLocation, $PasswordProfile)
    Write-Count 'NewUser'; $script:S.Passwords += $PasswordProfile.Password
    if (-not $PasswordProfile.ForceChangePasswordNextSignIn) { throw 'must force change' }
    Add-FakeUser @{ DisplayName = $DisplayName; UserPrincipalName = $UserPrincipalName; EmployeeId = $EmployeeId; CompanyName = $CompanyName; Department = $Department; JobTitle = $JobTitle; AccountEnabled = [bool]$AccountEnabled } }
function Update-MgUser { [CmdletBinding()] param([string]$UserId, [switch]$AccountEnabled, $Department, $JobTitle)
    $u = $script:S.Users[$UserId]
    if ($PSBoundParameters.ContainsKey('AccountEnabled')) { $u.AccountEnabled = [bool]$AccountEnabled; Write-Count 'Block' } else { Write-Count 'UpdateUser' }
    if ($Department) { $u.Department = $Department }; if ($JobTitle) { $u.JobTitle = $JobTitle } }
function Revoke-MgUserSignInSession { [CmdletBinding()] param([string]$UserId) Write-Count 'Revoke'; $script:S.Revoked += $UserId; $true }
function Get-MgGroup { [CmdletBinding()] param([string]$Filter, [string[]]$Property) Select-ByFilter @($script:S.Groups.Values) $Filter }
function New-MgGroup { [CmdletBinding()] param($DisplayName, [switch]$MailEnabled, [switch]$SecurityEnabled, $MailNickname, $Description)
    Write-Count 'NewGroup'; $g = [pscustomobject]@{ Id = [guid]::NewGuid().ToString(); DisplayName = $DisplayName }; $script:S.Groups[$g.Id] = $g; $script:S.Members[$g.Id] = @(); $g }
function New-MgGroupMember { [CmdletBinding()] param($GroupId, $DirectoryObjectId)
    if ($script:S.NotFoundOnce) { $script:S.NotFoundOnce = $false; throw '[Request_ResourceNotFound] : Resource does not exist' }
    if ($DirectoryObjectId -in $script:S.Members[$GroupId]) { throw 'One or more added object references already exist' }
    Write-Count "Add:$($script:S.Groups[$GroupId].DisplayName)"; $script:S.Members[$GroupId] += $DirectoryObjectId }
function Remove-MgGroupMemberByRef { [CmdletBinding()] param($GroupId, $DirectoryObjectId)
    if ($script:S.FailRemove) { throw 'Insufficient privileges' }
    if ($DirectoryObjectId -notin $script:S.Members[$GroupId]) { throw 'not a member' }
    Write-Count "Remove:$($script:S.Groups[$GroupId].DisplayName)"; $script:S.Members[$GroupId] = @($script:S.Members[$GroupId] | Where-Object { $_ -ne $DirectoryObjectId }) }
function Get-MgUserMemberOf { [CmdletBinding()] param($UserId, [switch]$All)
    foreach ($g in $script:S.Groups.Values) { if ($UserId -in $script:S.Members[$g.Id]) { [pscustomobject]@{ Id = $g.Id; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.group'; displayName = $g.DisplayName } } } }
    foreach ($n in $script:S.Units.Values) { if ($UserId -in $script:S.UnitMembers[$n.Id]) { [pscustomobject]@{ Id = $n.Id; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.administrativeUnit'; displayName = $n.DisplayName } } } } }
function Get-MgReportAuthenticationMethodUserRegistrationDetail { [CmdletBinding()] param([switch]$All)
    if (-not $script:S.Premium) { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
    $script:S.Users.Values | ForEach-Object { [pscustomobject]@{ Id = $_.Id; IsMfaRegistered = $_.Department -eq 'IT' } } }
function Get-MgRoleManagementDirectoryRoleDefinition { [CmdletBinding()] param([string]$Filter) $null = $Filter -match "'(.*)'"; [pscustomobject]@{ Id = "role-$($Matches[1])"; DisplayName = $Matches[1] } }
function Get-MgRoleManagementDirectoryRoleAssignment { [CmdletBinding()] param([string]$Filter) Select-ByFilter $script:S.Assignments $Filter }
function New-MgRoleManagementDirectoryRoleAssignment { [CmdletBinding()] param($PrincipalId, $RoleDefinitionId, $DirectoryScopeId) Write-Count 'Assign'; $script:S.Assignments += [pscustomobject]@{ PrincipalId = $PrincipalId; RoleDefinitionId = $RoleDefinitionId; DirectoryScopeId = $DirectoryScopeId } }
function New-MgRoleManagementDirectoryRoleEligibilityScheduleRequest { [CmdletBinding()] param($BodyParameter) Write-Count 'Pim'; $script:S.Pim += $BodyParameter; [pscustomobject]@{ Status = 'Provisioned' } }
function Get-MgDirectoryAdministrativeUnit { [CmdletBinding()] param([string]$Filter) Select-ByFilter @($script:S.Units.Values) $Filter }
function New-MgDirectoryAdministrativeUnit { [CmdletBinding()] param($DisplayName, $Description) Write-Count 'NewUnit'; $n = [pscustomobject]@{ Id = [guid]::NewGuid().ToString(); DisplayName = $DisplayName }; $script:S.Units[$n.Id] = $n; $script:S.UnitMembers[$n.Id] = @(); $n }
function Get-MgDirectoryAdministrativeUnitMember { [CmdletBinding()] param($AdministrativeUnitId, [switch]$All) $script:S.UnitMembers[$AdministrativeUnitId] | ForEach-Object { [pscustomobject]@{ Id = $_ } } }
function New-MgDirectoryAdministrativeUnitMemberByRef { [CmdletBinding()] param($AdministrativeUnitId, $BodyParameter) Write-Count 'AddUnitMember'; $script:S.UnitMembers[$AdministrativeUnitId] += ($BodyParameter['@odata.id'] -split '/')[-1] }
function Get-MgIdentityConditionalAccessPolicy { [CmdletBinding()] param([switch]$All) $script:S.Policies }
function New-MgIdentityConditionalAccessPolicy { [CmdletBinding()] param($BodyParameter) Write-Count 'NewPolicy'
    $o = $BodyParameter | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    foreach ($n in 'includeUsers', 'includeGroups', 'includeRoles', 'excludeGroups') { if (-not $o.conditions.users.PSObject.Properties[$n]) { $o.conditions.users | Add-Member $n @() } }
    $o | Add-Member id ([guid]::NewGuid().ToString()); $script:S.Policies += $o; $o }
function Update-MgIdentityConditionalAccessPolicy { [CmdletBinding()] param($ConditionalAccessPolicyId, $State) Write-Count 'PolicyState'; ($script:S.Policies | Where-Object id -eq $ConditionalAccessPolicyId).state = $State }
Export-ModuleMember -Function *
