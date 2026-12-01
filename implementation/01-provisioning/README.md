# 01 — Provisioning (site, lists, views, permissions)

> **Two routes, same result.**
> - **No PowerShell:** the **F0 setup flow** in [`setup-flow/`](setup-flow/README.md). It needs no app registration or admin consent and runs as you (site owner). **This is the route for SCBX.**
> - **PowerShell:** `Provision-AppRegistry.ps1` (below). It needs PnP PowerShell and an Entra app registration.

`Provision-AppRegistry.ps1` builds design v0.2 §5, §6 and §8 on an existing SharePoint site. It covers breakdown tasks AR-11 to AR-15 and AR-20 to AR-21.

> **Run it against a test site first** (for example `SCBX-AppRegistry-Test`). The script has not been run against a live tenant yet. Fix any error on the test site, then run it on the production site. It is idempotent: re-running it skips anything that already exists.

## 1. Prerequisites

| # | Item | Who |
|---|---|---|
| 1 | PowerShell 7.2 or later on your organization device | You |
| 2 | `Install-Module PnP.PowerShell -Scope CurrentUser` (version 2.x or later) | You |
| 3 | **Entra ID app registration for PnP PowerShell** (one time, see §2) | Entra / M365 admin |
| 4 | Site created: private team site **without** a Microsoft 365 group, e.g. `https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry` | SharePoint admin or self-service |
| 5 | You are **Site Collection Admin** on the site. This is needed for the permission steps, which break inheritance on restricted lists | SharePoint admin |
| 6 | Entra ID security groups created (AR-10): `AppReg-Admins`, `AppReg-Contributors`, `AppReg-Readers`, `AppReg-Finance`. Note each group's **Object ID** | IAM |
| 7 | Service account UPN (O2), e.g. `svc-appregistry@scbx.com` | IAM |

## 2. App registration for PnP PowerShell

Microsoft retired the shared "PnP Management Shell" app in September 2024, so each tenant needs its own. Ask your Entra admin for one of these:

**Option 1: the admin runs the PnP helper.**

```powershell
Register-PnPEntraIDAppForInteractiveLogin -ApplicationName "PnP PowerShell - AppRegistry" -Tenant <tenant>.onmicrosoft.com
```

The command creates the app and opens the consent screen. Note the **Client ID** it prints.

**Option 2: the admin creates the app manually in the Entra portal.**

- Platform: *Mobile and desktop applications*, redirect URI `http://localhost`
- *Allow public client flows* = Yes
- Delegated API permission: **SharePoint → AllSites.FullControl**, with admin consent

The app only acts with **your** permissions (delegated). It can't do anything you can't already do.

## 3. Run

```powershell
cd implementation/01-provisioning

./Provision-AppRegistry.ps1 `
  -SiteUrl            https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry-Test `
  -ClientId           <client-id-from-step-2> `
  -ServiceAccountUpn  svc-appregistry@scbx.com `
  -AdminsGroupId      <object-id> `
  -ContributorsGroupId <object-id> `
  -ReadersGroupId     <object-id> `
  -FinanceGroupId     <object-id> `
  -EscalationDL       ccoe-escalation@scbx.com `
  -TestRecipient      ccoe-registry@scbx.com `
  -AlertsTeamId       <team-id> `
  -AlertsChannelId    <channel-id> `
  -CostOption         A
```

- Add `-SkipPermissions` for a first dry run when groups or the service account don't exist yet. Re-run without it later.
- `-CostOption B` skips `License_Financials` (decision O4).
- To get Team and Channel IDs: in Teams, open the channel's **⋯ → Get link to channel**. `groupId=` is the Team ID, and the part after `/channel/` (URL-decoded) is the Channel ID. You can also set these later in the `Config` list.

## 4. What the script creates

| List (URL) | Purpose |
|---|---|
| `Applications` (`Lists/Applications`) | §5.2 |
| `Technology` (`Lists/Technology`) | §5.3 |
| `Licenses & Contracts` (`Lists/Licenses`) | §5.4, including calculated `NoticeDeadline` |
| `App-Technology Map` (`Lists/AppTechMap`) | §5.5 |
| `Ref_Units` (`Lists/RefUnits`), `Ref_Vendors` (`Lists/RefVendors`) | §5.6 |
| `Config` (`Lists/Config`) | §5.6, seeded. Columns: `Title` = key, `ConfigValue`, `ConfigDescription` |
| `Notification_Log` (`Lists/NotificationLog`) | §5.6. `LogKey` is unique |
| `License_Financials` (`Lists/LicenseFinancials`) | §5.6, Option A only. `Title` = LicenseID |
| `Registry Backups` (`RegistryBackups`) | F7 backup library |

The list **URLs** are fixed because the flows call SharePoint REST through `GetList('/sites/<site>/Lists/<Url>')`. Don't rename the URLs. Display names can be changed.

The script creates 11 views. The 12th, the Licenses **Calendar** view, is created by hand (§5 below).

Permissions:

| Principal | Site | Restricted lists |
|---|---|---|
| AppReg-Admins | Full Control | Config: Full Control. Notification_Log, Registry Backups: Read. License_Financials: Full Control |
| AppReg-Contributors | **Contribute without delete** (custom level) | No access |
| AppReg-Readers | Read | No access |
| AppReg-Finance | Read | License_Financials: Contribute |
| Service account | Contribute | Config, Notification_Log, Registry Backups: Contribute. License_Financials: Read |

## 5. Manual steps after the script

| # | Step | Where |
|---|---|---|
| M1 | Apply the sensitivity label (O3) | Site → Settings → Site information → Sensitivity |
| M2 | Set external sharing to **Only people in your organization** | SharePoint admin center → Sites → Active sites → site → Sharing |
| M3 | Confirm the time zone is **(UTC+07:00) Bangkok, Hanoi, Jakarta** (the script tries to set it) | Site settings → Regional settings |
| M4 | Licenses list → **Create view → Calendar**, name `Calendar`, start and end date = `Expiry Date`, title = `Title` | Licenses list |
| M5 | Conditional form fields (Applications → New → Edit form → Edit columns → ⋮ → Edit conditional formula): **RTO** and **RPO**: `=if([$Criticality] == 'Critical' \|\| [$Criticality] == 'High', 'true', 'false')`. **Planned Retirement**: `=if([$Lifecycle] == 'Retiring', 'true', 'false')` | Applications list form |
| M6 | Replace the placeholder choice values for **Support Group** (JSM queues) and **Data Classification** (SCBX standard) | List settings → column |
| M7 | Add Teams tabs to the CCoE channel: Lists tab (Applications, Licenses) and later the Power BI report | Teams channel |

## 6. Check after the run (G1)

- [ ] All lists exist with the columns in design §5. Check internal names in List settings, where the column URL ends `Field=<InternalName>`
- [ ] Add one test application by hand: the required fields are enforced, and system fields (`Completeness`, `NextReviewDate`, `OwnerIssue`) are not on the form
- [ ] Save two applications with the same App ID: the second is rejected
- [ ] As a Contributor test user: you can edit but the **Delete** command is missing (T20)
- [ ] As a Reader test user: you can't edit (T7)
- [ ] As a Contributor: `Config`, `Notification_Log` and `License_Financials` are not visible
