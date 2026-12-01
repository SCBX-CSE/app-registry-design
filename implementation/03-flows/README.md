# 03 — Power Automate flow build sheets

Build the flows in this order (breakdown E4). Each sheet gives the trigger, every action with its exact name, and the expressions, plus the tests for that flow.

| Order | Sheet | Flow(s) | Effort |
|---|---|---|---|
| 1 | [00-Common-Setup-and-Patterns.md](00-Common-Setup-and-Patterns.md) | Site address Composes, package export/import, shared patterns, request limits | 0.5 PD |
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

## Moving flows to the SCBX tenant and to the service account (O2)

Default route: build in the test tenant as plain flows, then **export them as packages** (Common §1, Route A).

1. In the test tenant, export each flow: *My flows* → ⋯ → *Export* → **Package (.zip)**.
2. Sign in to Power Automate in the SCBX tenant **as `svc-appregistry`** (or as yourself until it exists). Then go to *My flows* → *Import* → **Import package (Legacy)** → choose or create a connection for each connector.
3. In every flow, set the `SiteUrl` and `SiteRel` Composes to the SCBX site. In F4a–F4d, re-select site and list in the trigger, and set the trigger-condition email to the account that owns the connections.
4. Share each flow with a Registry Admin as **co-owner**.
5. Re-run the smoke tests: F4 (T15), F1 (T1), and one failure alert.

If the SCBX environment supports solutions (Dataverse), Route B works too. Switch connection references instead of re-importing.

## Go-live (AR-73)

1. Production site provisioned, real data imported, F4 switched on.
2. Delete any `Notification_Log` items created by test-mode runs on the production site.
3. Set `Config.NotifyMode = Live`.
4. Switch on F1, F2, F5, F6, and F7. Watch the next F1 run.
