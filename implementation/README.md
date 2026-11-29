# Implementation pack — SCBX Application & Technology Registry

Build assets for [design v0.2](../app_registry_design_v0.2.md), following the [implementation breakdown v0.2](../app_registry_implementation_breakdown_v0.2.md). Everything here runs on an **organization device**, signed in with your SCBX account.

> **Status: draft, not yet run against a tenant.** The scripts and build sheets were written and reviewed by hand, but not executed. Run everything against a **test site** first (for example `SCBX-AppRegistry-Test`), then repeat on production. Please log issues you find, or fix them here.

| Folder | What | Breakdown tasks |
|---|---|---|
| [`01-provisioning/`](01-provisioning/README.md) | `Provision-AppRegistry.ps1` (PnP PowerShell) creates the lists, columns, views, formatting, permission level, permissions, and Config seed | AR-11 – AR-15, AR-20 – AR-22 |
| [`02-data/`](02-data/README.md) | Excel collection template, `Import-AppRegistryData.ps1` (validate + import), test data for T1–T20 | AR-30 – AR-35, AR-70 |
| [`03-flows/`](03-flows/README.md) | Step-by-step build sheets for flows F1, F2, F4a–d, F5, F6, F7, and shared patterns | AR-40 – AR-47 |
| [`04-powerbi/`](04-powerbi/README.md) | Power Query files, DAX measures, model, and the 5-page layout | AR-50 – AR-54 |

## Order of work

```
Week 0   Request: Entra app registration for PnP (01 §2), service account (O2), Power BI Pro (AR-05),
         Entra groups (AR-10), test + production sites. Send the data template (02 §1).
Week 1   01: run provisioning on TEST → G1 checks → manual steps M1–M7
         02: import test-data on TEST
Week 2–3 03: build flows on TEST in a solution (F4 → F1 → F2 → F5 → F6 → F7), run T1–T20
         02: validate and clean real data (-ValidateOnly)
Week 3–4 04: build the Power BI report against TEST, then repoint SiteUrl to PROD
Week 4–5 01 on PROD → 02 import real data → export/import the flow solution to PROD (or rebuild)
         → switch connection references to the service account → UAT → go-live (03 README)
```

## What you need on the device

- PowerShell 7.2+ with `PnP.PowerShell` (and `ImportExcel` to read `.xlsx` directly)
- Power BI Desktop
- A browser signed in to make.powerautomate.com (same environment as the solution)

## Decisions still open that affect these assets

| Open item | Where it matters |
|---|---|
| O3 data classification values | `Choice.DataClassification` in both scripts and the template `_Lists` sheet (placeholder values) |
| Support Group values (JSM queues) | Same places (placeholder values, fill-in allowed) |
| O4 cost option | `-CostOption A/B` in provisioning; F7 list array; cost report |
| O7 Jira instance | Not used by these assets (AR-60 – AR-62 are configuration only) |
