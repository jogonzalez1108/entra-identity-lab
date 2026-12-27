# Evidence log

## Live tenant observations

On December 27, 2026, I reviewed the Microsoft Entra directory and its audit events from December 26. The lab had nine security groups: four for departments, four for applications and one for all staff. The all-staff group had 24 direct members at review time.

| Scenario | Evidence from Microsoft Entra | What remains to verify |
| --- | --- | --- |
| Joiner | The audit log recorded successful user creation and group additions. | Reconcile all 25 users with the CSV and access map, then repeat provisioning to check for unintended changes. |
| Mover | Two membership removals preceded a user update and two membership additions. | Compare the same user's groups before and after the move against the access map. |
| Leaver | For the same account, a successful disable event was followed by a refresh-token validity update and three successful group membership removals. | Confirm that a fresh sign-in attempt is denied. The audit log alone cannot establish when every active session ended. |

## Automated tests

[GitHub Actions run #1](https://github.com/jogonzalez1108/entra-identity-lab/actions/runs/52033682841) recorded **25 passed, 0 failed** on commit `b34f307`. The tests used an in-memory tenant. One regression test verified that running the joiner script again leaves a disabled account disabled, even if it still appears in the CSV.

## Live validation checklist

Mark an item only after running it in the lab tenant. Redact tenant IDs, object IDs, real names, email addresses and IP addresses from screenshots.

| Check | Date | Result | Evidence |
|---|---|---|---|
| Joiner creates 25 users | | Pending | |
| Second joiner run changes nothing | | Pending | |
| Mover loses old groups and gains new ones | | Pending | |
| Leaver cannot sign in | | Pending | |
| Break-glass account can sign in | | Pending | |
| CA001 blocks and allows as expected | | Pending | |
| CA002 blocks and allows as expected | | Pending | |
| CA003 blocks and allows as expected | | Pending | |
| PIM role activates and expires | | Pending | |
| Managed identity reads the secret | | Pending | |
| KQL finds a failed sign-in I caused | | Pending | |
| All Azure resources deleted | | Pending | |

## Leaver timing

Time both methods with the same user setup. Record only values you measured.

| Method | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| Portal, by hand | | | |
| `Disable-LabUser.ps1` | | | |

## What failed and how I fixed it

-
