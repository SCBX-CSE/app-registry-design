# 03 — Power Automate flow build sheets

Build the flows in this order (breakdown E4). Each sheet gives the trigger, every action with its exact name, and the expressions, plus the tests for that flow.

| Order | Sheet | Flow(s) | Effort |
|---|---|---|---|
| 1 | [00-Common-Setup-and-Patterns.md](00-Common-Setup-and-Patterns.md) | Solution, environment variables, connection references, shared patterns | 0.5 PD |
| 2 | [F4-Record-Maintenance.md](F4-Record-Maintenance.md) | F4a–F4d | 1.5 PD |
| 3 | [F1-Daily-Expiry-and-Notice.md](F1-Daily-Expiry-and-Notice.md) | F1 | 3.5 PD (incl. message content) |
| 4 | [F2-Weekly-Review-Reminder.md](F2-Weekly-Review-Reminder.md) | F2 | 0.5 PD |
| 5 | [F5-Weekly-CCoE-Digest.md](F5-Weekly-CCoE-Digest.md) | F5 | 0.5 PD |
| 6 | [F6-Monthly-Owner-and-EoS-Check.md](F6-Monthly-Owner-and-EoS-Check.md) | F6 | 1.0 PD |
| 7 | [F7-Monthly-Backup-Export.md](F7-Monthly-Backup-Export.md) | F7 | 0.5 PD |

Build F4 first. The other flows rely on IDs and completeness being maintained, and F4 is the simplest place to prove the solution, connection references, and MERGE pattern work.

## Before you start

- Lists provisioned (`01-provisioning`) and test data imported (`02-data/test-data`) on the **test site**.
- `Config.NotifyMode = Test` and `Config.TestRecipient` = your email or the CCoE DL.
- `Config.AlertsTeamId` / `AlertsChannelId` set, and your account (later the service account) is a member of that team.

## Switching to the service account (O2)

1. Create connections signed in as `svc-appregistry` (SharePoint, Office 365 Outlook, Microsoft Teams, Office 365 Users).
2. Solution → **Connection references** → point each one to the service-account connection.
3. In F4a–F4d, change the trigger condition email to the service account.
4. Add the service account as **co-owner** of every flow, and keep a Registry Admin as co-owner.
5. Re-run the smoke tests: F4 (T15), F1 (T1), and one failure alert.

## Go-live (AR-73)

1. Production site provisioned, real data imported, F4 switched on.
2. Delete any `Notification_Log` items created by test-mode runs on the production site.
3. Set `Config.NotifyMode = Live`.
4. Switch on F1, F2, F5, F6, and F7. Watch the next F1 run.
