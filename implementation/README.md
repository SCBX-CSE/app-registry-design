# Implementation pack — SCBX Application & Technology Registry

Build assets for [design v0.2](../app_registry_design_v0.2.md), following the [implementation breakdown v0.2](../app_registry_implementation_breakdown_v0.2.md). Everything here runs on an **organization device**, signed in with your SCBX account.

> **Status: draft, not yet run against a tenant.** The scripts and build sheets were written and reviewed by hand, but not executed. Run everything against a **test site** first (for example `SCBX-AppRegistry-Test`), then repeat on production. Please log issues you find, or fix them here.

| Folder | What | Breakdown tasks |
|---|---|---|
| [`01-provisioning/`](01-provisioning/README.md) | **F0 setup flow** (no PowerShell, [`setup-flow/`](01-provisioning/setup-flow/README.md)) or `Provision-AppRegistry.ps1`: create the lists, columns, views, formatting, and Config seed. Permissions are set by hand (flow route) or by the script | AR-11 – AR-16, AR-20 – AR-22 |
| [`02-data/`](02-data/README.md) | Excel collection template, **F8 import flow** (or `Import-AppRegistryData.ps1`), test data for T1–T20 | AR-30 – AR-36, AR-70 |
| [`03-flows/`](03-flows/README.md) | Step-by-step build sheets for flows F1, F2, F4a–d, F5, F6, F7, and shared patterns | AR-40 – AR-47 |
| [`04-powerbi/`](04-powerbi/README.md) | Power Query files, DAX measures, model, and the 5-page layout | AR-50 – AR-54 |

## Order of work

No-PowerShell route (chosen for SCBX). TEST = site in your Business Basic test tenant, PROD = SCBX site.

```
Week 0   Request: service account (O2), Power BI Pro (AR-05), Entra groups (AR-10), PROD site with you as owner.
         Send the data template (02 §1). Create the TEST site.
Week 1   01: build F0 on TEST, run, G1 checks, manual steps P1–P6 (setup-flow README)
         02: build F8 on TEST, import AppRegistry_TestData.xlsx sheet by sheet
Week 2–3 03: build flows on TEST as plain flows (F4 → F1 → F2 → F5 → F6 → F7), run T1–T20
         02: owners complete the real workbook (IDs filled in, drop-down values only)
Week 3–4 04: build the Power BI report against TEST, then change SiteUrl/SiteRelUrl to PROD
Week 4–5 Export F0, F8, F1–F7 as packages → import in SCBX (as svc-appregistry) → run F0 on PROD
         → P1–P6 → F8 real data → switch on F4 → UAT → go-live (03 README)
```

Never put real SCBX data in the test tenant. Only flow definitions and test data go there.

## What you need on the device

- Flow route: only a browser (Power Automate, SharePoint) and Excel
- Script route: PowerShell 7.2+ with `PnP.PowerShell` (and `ImportExcel` to read `.xlsx` directly)
- Power BI Desktop
- A browser signed in to make.powerautomate.com (same environment as the solution)

## Decisions still open that affect these assets

| Open item | Where it matters |
|---|---|
| O3 data classification values | `Choice.DataClassification` in both scripts and the template `_Lists` sheet (placeholder values) |
| Support Group values (JSM queues) | Same places (placeholder values, fill-in allowed) |
| O4 cost option | `-CostOption A/B` in provisioning; F7 list array; cost report |
| O7 Jira instance | Not used by these assets (AR-60 – AR-62 are configuration only) |
