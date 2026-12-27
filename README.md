# Entra Identity Lab

Joiner, mover and leaver automation, Conditional Access as code, and identity monitoring for a fictional company, **Contoso Lab** (25 users, 4 departments).

> This is a personal lab. The company and its users are fictional, and nothing here comes from an employer.
>
> **Live lab:** Microsoft Entra audit logs show user creation, group membership changes and account disablement in a personal tenant with nine lab security groups. For one disabled account, the logs also show a refresh-token validity update and three group membership removals.
>
> **Automated tests:** [GitHub Actions](https://github.com/jogonzalez1108/entra-identity-lab/actions/runs/52033682841) passed all 25 tests against an in-memory tenant, including a check that rerunning the joiner script leaves disabled accounts disabled. The Bicep templates compile. See the [evidence log](docs/evidence.md) for the live observations and remaining checks.

## The problem

Manual account changes leave gaps: new hires wait for access, people who change teams keep their old permissions, and leavers keep active sessions. This lab automates those three moments, protects sign-in, and leaves an audit trail.

## Architecture

```mermaid
flowchart LR
    CSV[users.csv] --> J[New-LabUser]
    MAP[access-map.json] --> J & M[Set-LabUserRole]
    J & M & L[Disable-LabUser] --> G[Microsoft Graph]
    P[policies/*.json] -->|report-only| G
    G --> E[Entra ID]
    J & M & L --> LOG[JSON Lines log]
    E -->|sign-in and audit logs| LA[Log Analytics] --> K[KQL queries]
    AA[Automation account<br/>managed identity] -->|read secret| KV[Key Vault]
```

## What is included

| Path | Purpose |
|---|---|
| `scripts/New-LabGroup.ps1` | Creates the groups in the access map |
| `scripts/New-LabUser.ps1` | Joiner: validates a CSV, creates users, assigns groups |
| `scripts/Set-LabUserRole.ps1` | Mover: removes old access, then grants new access |
| `scripts/Disable-LabUser.ps1` | Leaver: blocks sign-in, revokes sessions, removes groups |
| `scripts/Get-LabIdentityReport.ps1` | Inactive accounts and missing MFA |
| `scripts/New-LabAdminUnit.ps1` | Help desk role limited to business users |
| `scripts/Import-LabConditionalAccess.ps1` | Creates policies in report-only mode |
| `scripts/Set-LabConditionalAccessState.ps1` | Enables one policy at a time, with checks |
| `scripts/Export-LabConditionalAccess.ps1` | Exports live policies without tenant IDs |
| `scripts/New-LabPimEligibility.ps1` | Time-bound eligibility for a directory role |
| `azure/` | Budget, Key Vault, managed identity, Log Analytics and KQL |
| `tests/` | Offline tests; no tenant or network needed |

## Design decisions

- **Wrong-tenant protection.** Every script compares the signed-in tenant with `lab.config.json` and stops if they differ.
- **Lab users only.** Mover and leaver scripts act only on accounts marked `Contoso Lab` with a `LAB-` employee ID. The break-glass account is always refused.
- **Safe to repeat.** A second run with the same input changes nothing. Partial failures are repaired by running the command again.
- **A joiner run never re-enables a leaver.** Disabled accounts still listed in the CSV are reported and skipped.
- **Block, revoke, then clean up.** If group removal fails, the leaver is already locked out.
- **Report-only first.** Policy import fails if a template is enabled or does not exclude the break-glass account.
- **No passwords in output or logs.** Initial passwords are random, discarded, and must be changed at first sign-in.

## Known limits

- Access tokens that were already issued can remain valid until they expire, unless the app supports continuous access evaluation.
- The offline tests check script logic. They do not prove Microsoft Graph behavior, permissions or licensing.
- Inactivity, MFA registration, Conditional Access and scoped administrators need Entra ID P1 or P2. PIM needs P2 or Entra ID Governance.
- A budget sends alerts. It does not stop spending.

## Try it

Offline, with PowerShell 7.2 or later:

```powershell
pwsh -NoProfile -File ./tests/Invoke-LabTests.ps1
```

Against your own lab tenant:

```powershell
Install-Module Microsoft.Graph -Scope CurrentUser
Copy-Item lab.config.example.json lab.config.json   # fill it in; Git ignores it
Connect-MgGraph -TenantId <lab-tenant-id> -Scopes 'User.ReadWrite.All','Group.ReadWrite.All'
./scripts/New-LabGroup.ps1 -WhatIf
./scripts/New-LabUser.ps1 -WhatIf
```

Remove `-WhatIf` when the preview looks right. Never point this at a production tenant.
