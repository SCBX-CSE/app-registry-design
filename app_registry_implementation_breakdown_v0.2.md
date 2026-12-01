# SCBX Application & Technology Registry — Design Review & Implementation Breakdown

| Item | Detail |
|---|---|
| Document | Design review and implementation breakdown for the SCBX Application & Technology Registry (M365 option) |
| Version | 0.2 (Draft for review) |
| Date | 29 Nov 2026 |
| Based on | [`app_registry_design_v0.2.md`](app_registry_design_v0.2.md). The review in §2 was done on [v0.1](app_registry_design_v0.1.md) |
| Related | CSE Jira Operating Model v0.3 (§5.2 application register, §14.3 lifecycle dates) |
| Status | Draft |

---

## 1. Summary

The design v0.1 review found 20 issues. **All 20 are resolved in design v0.2**, and §2 shows where each fix is. The architecture did not change. The fixes are in the data model, the flow rules, security, and reporting.

The main changes are:

- automation now writes **only when a value changes**, so version history keeps human edits;
- a **notice-deadline alert** based on each contract's notice period;
- the registry is the **only source of expiry reminders** and is the CSE application register;
- cost data is in a **restricted list**;
- there is a new **monthly owner check** (F6) and **backup export** (F7).

**Platform decided (O9, 29 Nov 2026): Microsoft 365.** Everyone in the organization already uses M365, and Lists, Power Automate, and Power BI are confirmed in the subscription. JSM Assets was considered and not selected (design §13.1). Power BI Pro is requested for the report author, the backup admin, and any agreed viewer who doesn't already have it (O1 closed). Staff without Pro use the Lists views and the weekly digest.

Plan: **about 5–6 weeks elapsed, about 36 person-days of builder effort** (§4).

**Build route (O10, 1 Dec 2026): no PowerShell.** The PnP app registration is unlikely to be approved. Lists are created by the **F0 setup flow** and data is loaded by the **F8 import flow**. Both are built and tested in a personal Business Basic test tenant, then moved to SCBX as flow packages. Permissions are set by hand (AR-16, AR-36).

---

## 2. Design Review Findings and Resolution

Severity: **High** = must fix before build. **Medium** = fix during build. **Low** = improvement or clarification. All items are **resolved in design v0.2**.

### 2.1 High

| # | Finding (v0.1) | Resolution in v0.2 | Design § |
|---|---|---|---|
| R1 | F1 wrote `DaysToExpiry` and `ExpiryBand` to every license every day. That created a new version daily, so human edits fell out of the 50-version history in about 7 weeks. | `DaysToExpiry` removed (views use `[Today]`, Power BI calculates). `ExpiryBand` and status written only on change. New principle "write only on change". Versioning raised to 500 | §2.3, §5.4, §7.1, §8.2 |
| R2 | `NoticePeriodDays` was not used. Contracts with long notice periods got the first alert after the notice deadline. | Calculated `NoticeDeadline`; NOTICE alert 30 days before it, applied when the notice deadline comes before the 90-day alert; notice deadline shown in all messages | §5.4, §7.1, §7.8 |
| R3 | Registry and CSE Jira lifecycle Tasks would both send reminders for the same dates and keep two application registers. | Registry is the CSE application register and the only reminder source. Jira lifecycle Tasks only for real CSE work. Decision O8 | §1, §2.3, §10, §16 |
| R4 | ID counter could assign duplicate IDs when items were created at the same time. | F4 concurrency = 1; IDs enforce unique values; import with IDs, then set counters | §5.2–5.4, §7.4 |

### 2.2 Medium

| # | Finding (v0.1) | Resolution in v0.2 | Design § |
|---|---|---|---|
| R5 | `AnnualCost` was in the main Licenses list, although §8.3 recommended a restricted list. | Moved `AnnualCost` and `ContractDoc` to restricted `License_Financials` (Option A as default) | §5.4, §5.6, §8.3 |
| R6 | F3 could not tell which column changed. | F3 merged into F4; uses "Get changes for an item or a file" | §7.3, §7.4 |
| R7 | `Completeness` was rewritten on every edit, adding versions. | Written only when it changes; one combined update per run | §7.4 |
| R8 | Nothing set `RenewalStatus = Expired`. | F1 sets Expired; Expired view filters on `ExpiryDate` | §6.1, §7.1 |
| R9 | Dedup key blocked the weekly expired repeat. | `LogKey` with an ISO-week key for expired repeats | §5.6, §5.7, §7.1 |
| R10 | No alert for technology end of support. | EoS ≤ 180 days in the weekly digest; monthly TechOwner notice | §7.5, §7.6 |
| R11 | Power BI could not detect disabled owners. | F6 monthly owner check with Office 365 Users; `OwnerIssue` columns, view, measure | §5.2, §7.6, §9, §12.3 |
| R12 | Required map `Title` was set by the flow after save. | `Title` not required and hidden; F4 sets it and handles duplicates | §5.5, §7.4 |
| R13 | `TODAY()` in the Power BI service is UTC (one day behind before 07:00 Bangkok time). | `Today BKK` measure used by all DAX date logic | §9.2 |
| R14 | Service account needs Teams and mailbox for notifications. | Teams license and team membership added to C2 and O2; posts as Flow bot (the connection still needs a Teams-licensed account) | §3, §7, §16 |

### 2.3 Low / clarifications

| # | Finding (v0.1) | Resolution in v0.2 | Design § |
|---|---|---|---|
| R15 | Auto-renew items used the same wording as manual renewals. | Auto-renew subject and body wording | §7.1, §7.8 |
| R16 | Views could reach the 12-lookup threshold. | Rule: max 8 lookup/person columns per view | §6.1, §11 |
| R17 | Design referred to JSM, but CSE uses Jira Software only. | §10 covers both instances; O7 confirms which carry the field | §10, §16 |
| R18 | Power BI viewer licensing not explicit. | A2, §9.1, and O1 state Pro per viewer or F64 capacity | §3, §9.1, §16 |
| R19 | 3-week plan ignored the service-account lead time. | 5–6 week plan with W0 prerequisites and gates | §14 |
| R20 | No interim handling while criticality definitions are open. | `CriticalityConfirmed` column, view, and assumption A6 | §3, §5.2, §6.1 |

Also added in v0.2: F7 backup flow, a rule for items created after several thresholds have passed (only the lowest threshold is sent), test cases T10–T20, and the JSM Assets comparison (§13.1, closed as O9).

---

## 3. Decisions Needed Before Build (Gate G0)

From design §16. Build tasks that depend on them are marked in §5.

| # | Decision / prerequisite | Owner | Blocks | Target |
|---|---|---|---|---|
| O9 | ~~Platform~~ **Closed 29 Nov 2026: Microsoft 365** | CCoE Lead | — | Closed |
| O10 | ~~Build route~~ **Closed 1 Dec 2026: no PowerShell** (F0 setup flow + F8 import flow, packages from a test tenant) | CCoE Lead | — | Closed |
| O1 | ~~Licensing~~ **Closed 29 Nov 2026:** Pro for author, backup admin, and agreed viewers (by request, AR-05); Lists views and digest for others | CCoE Lead | — | Closed |
| O2 | Service account: mailbox, Teams license and membership, Conditional Access | IAM | E4 (final ownership) | End W1 |
| O3 | Data classification and sensitivity label | Security | AR-11 | End W0 |
| O4 | Cost data Option A (default) or B | CCoE Lead / Procurement | AR-13 | End W0 |
| O5 | Source and owner of initial license data | Procurement | AR-33 | End W1 |
| O6 | Criticality definitions aligned with BIA | CCoE / Risk | Confirming criticality (not the load) | End W2 |
| O7 | Which Jira instance(s) carry the App ID field | Support Lead / CSE Team Lead | AR-61 | End W2 |
| O8 | Registry is the application register and the only reminder source | CSE Team Lead | AR-03, AR-41 go-live | End W0 |

---

## 4. Plan Overview

### 4.1 Phases

| Phase | Weeks | Goal | Exit gate |
|---|---|---|---|
| **P0 — Prepare** | W0 | Decisions, accounts, licenses, data request sent | **G0:** O3, O4, O8 closed; O2 and Pro licenses requested |
| **P1 — Foundation** | W1 | Site, groups, all lists, views, forms | **G1:** Lists reviewed by CCoE; test data entered by hand |
| **P2 — Data** | W1–W3 | Clean, load, and validate initial data | **G2:** 50 apps loaded, average completeness ≥ 80%, licenses loaded |
| **P3 — Automate** | W2–W3 | Flows F1, F2, F4–F7 in test mode | **G3:** Flow tests pass with notifications to CCoE only |
| **P4 — Report** | W3–W4 | Power BI dataset and 5 pages | **G4:** Counts match lists (T9) |
| **P5 — Validate & go live** | W4–W5 | UAT, security review, `NotifyMode = Live` | **G5:** UAT and security sign-off |
| **P6 — Hypercare** | W5–W6 | Watch runs, fix issues, hand over to BAU | **G6:** 2 weeks with no unexplained failed runs; runbook accepted |

### 4.2 Timeline

```mermaid
gantt
    title App Registry implementation (indicative)
    dateFormat  YYYY-MM-DD
    axisFormat  %d %b
    section P0 Prepare
    Decisions O1-O8, accounts          :p0, 2026-12-07, 5d
    section P1 Foundation
    Site, groups, lists, views, forms  :p1, after p0, 5d
    section P2 Data
    Data collection (owners, Procurement) :p2a, 2026-12-09, 10d
    Clean, import, validate            :p2b, after p1, 6d
    section P3 Automate
    Flows F1, F2, F4-F7 (test mode)    :p3, after p1, 8d
    section P4 Report
    Power BI dataset and pages         :p4, after p2b, 5d
    section P5 Validate
    UAT, security review, go-live      :p5, after p4, 5d
    section P6 Hypercare
    Hypercare and handover             :p6, after p5, 10d
```

Dates are indicative, starting Monday 7 Dec 2026. Shift them to your actual start and leave buffer for the year-end holidays.

**Critical path:** list build → flows F1/F4 → test run → UAT. Service account provisioning (O2) runs in parallel: flows are built under a Registry Admin account inside the solution and re-pointed through connection references when the account is ready. Data collection from owners is the second longest path, so send the template in W0 (AR-31).

### 4.3 Effort summary

| Epic | Person-days | Main role |
|---|---:|---|
| E0 Prepare & decide | 2.75 | CCoE Lead |
| E1 Foundation (site, security, lists) | 5.5 | Registry Admin / M365 builder |
| E2 User experience (views, formatting, forms) | 2.5 | M365 builder |
| E3 Data collection & load | 6.75 | Registry Admin + owners |
| E4 Automation (F1, F2, F4–F7) | 8.0 | Power Automate builder |
| E5 Reporting (Power BI) | 4.5 | Power BI builder |
| E6 Jira integration & alignment | 1.0 | CSE Team Lead / Jira Admin |
| E7 Test, security & go-live | 3.75 | Registry Admin + QA |
| E8 Hypercare & handover | 1.5 | Registry Admin |
| **Total** | **≈ 36** | |

Estimates are for builder effort only. They do not include owners' time to fill in data (about 0.5 hour per application).

---

## 5. Work Breakdown

Each task follows the CSE Jira model: one **Epic** per section below, one **Task** per row, **Domain = Internal Improvement** (Improvement Area: Solution Ownership), and effort in person-days (no story points). IDs `AR-xx` are working IDs. Replace them with Jira keys when the tasks are created. "Design §" points to [design v0.2](app_registry_design_v0.2.md). The build assets for E1–E5 (scripts, data template, flow build sheets, Power BI content) are in [`implementation/`](implementation/README.md).

Roles: **RA** = CCoE Registry Admin, **MB** = M365 / Lists builder, **PA** = Power Automate builder, **BI** = Power BI builder, **SEC** = Security, **IAM** = Identity team, **PROC** = Procurement, **AO** = Application Owners.

### E0 — Prepare & Decide

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-01 | Kick-off: confirm scope, RACI, and this plan with CCoE Lead; name 2–3 Registry Admins | §2, §12.1 | RA | 0.5 | — | Plan approved; admins named |
| AR-02 | Drive O3, O4, O6, O8 to closure; record outcomes in the design | §16 | RA | 1.0 | AR-01 | Each decision recorded with owner and date |
| AR-03 | Update CSE Jira Operating Model §5.2 and §14.3: registry = application register; registry owns reminders | §10 | CSE Team Lead | 0.5 | O8 | Jira model updated and reviewed |
| AR-04 | Request service account `svc-appregistry`: mailbox, Teams license and alerts-team membership, Power Automate, Power BI if needed, Conditional Access | §3 C2, §8.2, O2 | RA → IAM | 0.5 | AR-01 | Account signs in to SharePoint, Outlook, Teams, Power Automate; CA approved by Security |
| AR-05 | Agree the report viewer list with CCoE Lead; check who already has Power BI Pro; request Pro for the report author, the backup Registry Admin, and viewers without it | §9.1, O1 | RA → M365 Admin | 0.25 | AR-01 | Author has Pro before AR-50; every agreed viewer has Pro before the report is shared (AR-73) |

### E1 — Foundation: Site, Security, Lists

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-10 | Create Entra ID groups `AppReg-Admins`, `-Contributors`, `-Readers`, `-Finance` | §8.1 | IAM | 0.5 | AR-01 | Groups exist with initial members |
| AR-11 | Create private site `SCBX-AppRegistry`; disable external sharing; apply sensitivity label; map groups to permissions | §4.2, §8.1, §8.2 | MB | 0.5 | AR-10, O3 | Reader cannot edit; label shown on site |
| AR-12 | Create `Applications`, `Technology`, `Licenses & Contracts`, `App-Technology Map` with all columns, including `NoticeDeadline`, `CriticalityConfirmed`, and `OwnerIssue`; enforce unique IDs; index IDs and `ExpiryDate`; versioning 500 | §5.2–5.5, §8.2 | MB | 2.0 | AR-11 | Internal names match design; required fields enforced; map `Title` not required |
| AR-13 | Create `License_Financials` with broken inheritance (Finance + Admins), or skip if O4 = Option B | §5.6, §8.3 | MB | 0.5 | AR-12, O4 | Contributor cannot open the list |
| AR-14 | Create `Ref_Vendors`, `Ref_Units`, `Config` (all keys in §5.6, `NotifyMode=Test`), `Notification_Log` (unique indexed `LogKey`; service account write only), `Registry Backups` library (restricted) | §5.6 | MB | 0.5 | AR-11 | Config seeded; Log not editable by Contributors |
| AR-15 | Custom permission level **Contribute without delete** for Contributors | §8.1, §8.2 | MB | 0.5 | AR-11 | T20 passes |
| AR-16 | Build and test the **F0 setup flow** in the test tenant; export as package; import to SCBX and run on TEST/PROD sites; manual permission steps P1–P6 (`implementation/01-provisioning/setup-flow`) | §5, §6, §8 | MB / PA | 1.0 | AR-11 | F0 re-run creates nothing new; G1 checks pass |

### E2 — User Experience

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-20 | Build all 12 views, following the max-8 lookup columns rule | §6.1 | MB | 1.25 | AR-12 | Each view returns the expected rows on test data |
| AR-21 | JSON formatting for `ExpiryBand`, `Criticality`, `RenewalStatus` | §6.2 | MB | 0.5 | AR-12 | Colours readable in light and dark themes |
| AR-22 | Conditional form fields; hide system-maintained fields | §6.2 | MB | 0.5 | AR-12 | Fields show and hide correctly; system fields not editable on forms |
| AR-23 | Teams tabs (Lists + Power BI); "Application not listed?" link on Confluence / JSM portal | §6.3 | RA | 0.25 | AR-20 | Tabs visible to channel members |

### E3 — Data Collection & Load

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-30 | Build the Excel template with drop-downs, including the `LicenseFinancials` sheet; pre-fill apps from the SCBX Port list | App. A, B | RA | 0.5 | — | Template validated; dates `yyyy-mm-dd` |
| AR-31 | Send the template to app owners; send the license and financials sheets to Procurement (W0) | App. A | RA | 0.25 | AR-30 | Sent with a deadline; returns tracked |
| AR-32 | Clean application data: de-duplicate, assign `APP-###`, resolve owner emails to Entra users, `CriticalityConfirmed = No` until O6 is closed | §5.2, §5.7, A6 | RA | 1.5 | AR-31 | 50 apps; every owner resolves to an active Entra user |
| AR-33 | Clean technology and license data; assign `TEC-###` and `LIC-###`; set `NoticePeriodDays` (0 where none); build map rows | §5.3–5.5 | RA + PROC | 1.5 | AR-31, O5 | Each license has a Technology where required; no duplicate map pairs |
| AR-34 | Import in order: Ref → Technology → Applications → Licenses → Financials → Map; then set the `Config` ID counters to the highest imported numbers | §7.4 | RA | 1.0 | AR-12–14, AR-32, AR-33 | Row counts match source; lookups resolve |
| AR-36 | Build and test the **F8 Excel import flow**; import test workbook; export as package (`implementation/02-data/Import-Flow-F8.md`) | §5, §7.4 | PA | 1.25 | AR-16, AR-30 | Test workbook counts match; re-run creates nothing; Config counters set |
| AR-35 | Validation pass: completeness report; owners confirm their records | §7.4 | RA + AO | 0.75 | AR-34, AR-44 | Average completeness ≥ 80%; gaps sent to owners |

### E4 — Automation (Power Automate)

All flows follow the common rules in design §7: built in a solution with connection references; owned by the service account with an Admin co-owner; Bangkok time zone; `Config` read at start; `NotifyMode` respected; failure Scope posts to the alerts channel; write only on change.

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-40 | Scaffolding: solution, connection references, environment variables, error-handling template, `NotifyMode` switch | §7 | PA | 0.5 | AR-14 | A flow made to fail on purpose posts an alert; switching connection reference to another account works |
| AR-41 | **F1 Daily Expiry & Notice**: band, NOTICE, status, and dedup rules; lowest-due-threshold rule; impacted-app resolution; recipient matrix | §7.1 | PA | 3.0 | AR-40, AR-34 | T1–T5, T10–T12, T19 pass; at most one item update per band or status change |
| AR-42 | F1 message content: email HTML and Teams card, including notice deadline and auto-renew wording | §7.1, §7.8 | PA | 0.5 | AR-41 | T13 passes; CCoE Lead approves; renders in Outlook desktop and mobile |
| AR-43 | **F2 Weekly Review Reminder** with Unit Head escalation | §7.2 | PA | 0.5 | AR-40 | T14 passes |
| AR-44 | **F4 Record Maintenance** (one per list): IDs with concurrency 1, `NextReviewDate`, Completeness on change, map key and duplicates, single combined update | §7.4 | PA | 1.5 | AR-40 | T6, T15–T17 pass; no self-trigger loops in 50 test edits |
| AR-45 | **F5 Weekly CCoE Digest**, including notice deadlines, EoS ≤ 180 days, owner issues | §7.5 | PA | 0.5 | AR-41, AR-43 | Digest matches the list views on the same day |
| AR-46 | **F6 Monthly Owner Check & EoS Notice** | §7.6 | PA | 1.0 | AR-40 | T18 passes; TechOwner receives the EoS list |
| AR-47 | **F7 Monthly Backup Export** to `Registry Backups`, keeping 12 months | §7.7 | PA | 0.5 | AR-40 | CSVs open and row counts match |

### E5 — Reporting (Power BI)

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-50 | Workspace with group access; SharePoint List 2.0 connector with service-account credentials | §9.1 | BI | 0.5 | AR-05, AR-34 | Refresh succeeds |
| AR-51 | Star schema, Person columns expanded, Date table, bridge on Map; financials only in the restricted report | §9.1 | BI | 1.0 | AR-50 | Relationships validated |
| AR-52 | Measures, including `Today BKK`, `Notice Due 60d`, `Owner Issues` | §9.2 | BI | 0.75 | AR-51 | T9 passes when checked at 06:30 Bangkok time |
| AR-53 | Pages 1–5 | §9.3 | BI | 1.75 | AR-52 | CCoE Lead review; Impact page shows all apps for a selected license |
| AR-54 | Daily 09:00 refresh with failure alerts | §9.1 | BI | 0.5 | AR-53 | 3 consecutive successful refreshes |

### E6 — Jira Integration & Alignment

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-60 | App ID view or export (`AppID – Name`) for Jira field maintenance | §10 | RA | 0.25 | AR-34 | View exists; documented in the runbook |
| AR-61 | Configure the App ID field in the agreed Jira instance(s) and seed it from the registry | §10, O7 | Jira Admin | 0.5 | AR-60, O7, O8 | Field values match active registry apps |
| AR-62 | Monthly step: Registry Admin updates Jira values when apps are added or retired | §10, §12.2 | RA | 0.25 | AR-61 | Step in the runbook (AR-81) |

### E7 — Test, Security Review & Go-Live

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-70 | Execute test cases T1–T20 in test mode | §14.1 | RA / QA | 1.75 | E4, E5 | All pass, or defects logged with an owner |
| AR-71 | Security review: permissions, financials isolation, label, external sharing, service-account Conditional Access, no secrets in data | §8 | SEC | 0.5 | AR-13, AR-15 | Security sign-off recorded |
| AR-72 | UAT with 5–10 owners (one per owning unit, including a renewal owner and Procurement) | — | RA + AO | 0.75 | AR-70 | ≥ 80% of UAT users confirm records without help |
| AR-73 | Go-live: `NotifyMode = Live`; announcement and 1-page user guide; first review cycle starts | §5.6 | RA | 0.5 | AR-71, AR-72 | First live F1 run succeeds; announcement sent |
| AR-74 | Publish design v1.0 with all open items closed | §16 | RA | 0.25 | AR-02, AR-73 | v1.0 merged to `main` |

### E8 — Hypercare & Handover

| ID | Task | Design § | Role | PD | Depends | Acceptance criteria |
|---|---|---|---|---:|---|---|
| AR-80 | Two weeks of hypercare: daily check of run history and `Notification_Log`; fix defects | §12.2 | RA / PA | 0.75 | AR-73 | No unresolved P1/P2 defects |
| AR-81 | Admin runbook: choice values, Config thresholds, restore from recycle bin and from backup, re-pointing connections, lookup rule, monthly Jira update, quarterly data quality review | §6.1, §7, §11, §12 | RA | 0.5 | AR-80 | A second Admin completes a restore and a threshold change using only the runbook |
| AR-82 | Hand over to the BAU cadence; book the first quarterly data quality review | §12.2 | RA | 0.25 | AR-81 | Cadence in the CCoE calendar |

---

## 6. Test Cases

Test cases T1–T20 are in design v0.2 §14.1. T10–T20 cover the review fixes:

| Test | Fix covered |
|---|---|
| T10 | R2 notice deadline |
| T11 | R1 write on change |
| T12 | R8, R9 expired status and weekly repeat |
| T13 | R15 auto-renew wording |
| T14 | F2 escalation |
| T15 | R4 concurrent IDs |
| T16 | R6, R7 change detection and single update |
| T17 | R12 map duplicates |
| T18 | R11 owner check |
| T19 | Lowest-due-threshold rule |
| T20 | Contribute without delete |

---

## 7. Implementation Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Pro license requests not approved in time | Report author cannot publish; viewers cannot open the report | Request in W0 (AR-05). Build in Power BI Desktop meanwhile; publish when the license arrives. Lists views and digest cover the gap |
| Service account provisioning is slow (O2) | Flows can't run under the right owner | Build under an Admin account in the solution; re-point connection references when ready |
| Owners don't return data in time | Registry launches incomplete | Pre-fill from the SCBX Port list; owners only confirm; escalate via Unit Heads in W2 |
| License data scattered across Procurement and owners | Low expiry coverage at launch | Load certificates and the top-20 contracts by value first; others in a second wave |
| Year-end holidays fall in the plan window | Less availability for UAT | Run UAT in the first full week of January if the start slips past 7 Dec |
| CSE Jira model not updated (O8) | Duplicate reminders | AR-03 must be done before go-live (AR-73) |

---

## 8. Definition of Done (Project)

- All AR tasks Done, or explicitly deferred with an owner.
- T1–T20 passed in test mode. T1, T4, and T9 re-checked after go-live.
- Security and UAT sign-off recorded.
- Design v1.0 and the admin runbook merged in this repository.
- Two weeks of hypercare with no unexplained failed flow runs.
- CSE Jira Operating Model updated to point to the registry as the application register.
