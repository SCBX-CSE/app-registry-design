# SCBX Application & Technology Registry — Design Review & Implementation Breakdown

| Item | Detail |
|---|---|
| Document | Design review and implementation breakdown for the SCBX Application & Technology Registry (M365 option) |
| Version | 0.1 (Draft for review) |
| Date | 29 Nov 2026 |
| Based on | [`app_registry_design_v0.1.md`](app_registry_design_v0.1.md) (Solution Design v0.1, 24 Nov 2026) |
| Related | CSE Jira Operating Model v0.3 (§5.2 application register, §14.3 lifecycle dates) |
| Status | Draft |

---

## 1. Summary

The design is a good fit for the goal: a **lightweight application registry that works like ServiceNow but has no platform to run**. It covers about 50 applications with licenses, technology mapping, and expiry alerts. It has the right scope boundaries (no ITSM, no discovery). It sets a clear system of record and defines exit criteria for when the registry outgrows Lists.

The review found **4 high-severity issues** to fix before build (§2.1). The most important are:

1. The daily flow writes to every license every day, which **pushes real change history out of the 50-version audit trail** within about 7 weeks.
2. The 90-day first alert can arrive **after the vendor notice deadline** for contracts with long notice periods.
3. The registry and the **CSE Jira lifecycle-date tasks** would both remind owners about the same expiry dates.
4. Concurrent creates can generate **duplicate IDs**.

None of these change the architecture. They are fixed in the task breakdown below and should be added to the design as v0.2.

The original plan of about 3 weeks is realistic for the build only. With prerequisites (service account, licensing confirmation) and hypercare, plan for **about 5–6 weeks elapsed and about 33 person-days of effort** (§4).

---

## 2. Design Review

Severity: **High** = fix before build. **Medium** = fix during build. **Low** = improvement or clarification.

### 2.1 High

| # | Area (design §) | Finding | Recommendation | Task |
|---|---|---|---|---|
| R1 | Data model §5.4, F1 §7.1, NFR §11 | F1 writes `DaysToExpiry` and `ExpiryBand` to **every** active license **every day**. Each write creates a new list version. With 50 major versions kept (§8.2), real human edits fall out of history after about 50 days, which breaks the auditability claim in §11. It also adds about 500 flow actions a day. | Do not store `DaysToExpiry` in the list. Views already support `[Today]` filters on `ExpiryDate`, and Power BI computes days to expiry itself. Keep `ExpiryBand` but **write it only when the band changes** (at most 6 writes per record lifetime). Raise the version limit to 500 as well (low cost, small lists). | AR-12, AR-41 |
| R2 | F1 §7.1, §5.4 `NoticePeriodDays` | `NoticePeriodDays` is captured but never used. With fixed thresholds of 90/60/30/7, a contract with a 120-day notice period (common for enterprise support) gets its first alert 30 days **after** the cancellation or renegotiation deadline. | Add a **Notice deadline** alert: first notification at `ExpiryDate − NoticePeriodDays − 30`. Keep 90/60/30/7 for the rest. Add a computed `NoticeDeadline` date column (Calculated columns can do date arithmetic without TODAY). | AR-12, AR-41 |
| R3 | Integration §10 vs CSE Jira model §5.2, §14.3 | The CSE Jira operating model already plans (a) an "application register" in Confluence or a spreadsheet behind the Jira **Application** field, and (b) lifecycle-date Tasks (certificates, contracts, licenses, end of support) with their own lead-time reminders. Without a decision, there will be **two registers and two reminder systems** for the same dates. Owners would get duplicate alerts. | Decide (O8): **this registry is the application register** for the CSE Jira model, and the Jira Application field values come from `AppID – Name`. Expiry reminders come from the **registry only**. Jira lifecycle Tasks are created only when CSE has real work to do (for example, a renewal it coordinates), linked by App ID or License ID. Update §14.3 of the Jira model to match. | AR-03, AR-61 |
| R4 | F4 §7.4 ID generation | The `Config` counter is read-increment-write. Two items created at the same time (for example during bulk import or by two owners) can get the **same ID**. | Turn on trigger **concurrency control = 1** for F4. Turn on "Enforce unique values" on `AppID`, `TechID`, and `LicenseID` as a safety net. Bulk-import records with IDs already set, then set the counter to the highest imported value. | AR-44 |

### 2.2 Medium

| # | Area (design §) | Finding | Recommendation | Task |
|---|---|---|---|---|
| R5 | §5.4 vs §8.3 | §8.3 recommends moving cost to a restricted `License_Financials` list (Option A), but `AnnualCost` is still in the Licenses list in §5.4. If you build as written, cost is visible to every Contributor and Reader. | Close O4 before list build. If Option A, remove `AnnualCost` and `ContractDoc` from the Licenses list. Create `License_Financials` with broken inheritance. | AR-02, AR-13 |
| R6 | F3 §7.3 | The SharePoint trigger "When an item is created or modified" does not say **which** column changed. | Use the standard action **"Get changes for an item or a file (properties only)"** with the trigger window token (needs versioning, which is already on). **Merge F3 into F4** so that there is one flow per list and the trigger guard is easier to keep correct. | AR-44 |
| R7 | F4 §7.4 Completeness | Recalculating `Completeness` on every edit adds a second version for every human edit (this makes R1 worse). | Write `Completeness` only when the value changes. | AR-44 |
| R8 | §5.4 `RenewalStatus` = Expired | Nothing sets `RenewalStatus = Expired`. The "Expired" view filters on `ExpiryBand`, not status, so status and band can disagree. | In F1: when `ExpiryDate < Today` and status is Active, Renewal Planning, or Renewal In Progress, set status to **Expired**. Weekly repeat continues until the owner sets Renewed or Will Not Renew. | AR-41 |
| R9 | F1 dedup + weekly expired repeat | The log key `ItemID + Threshold` blocks the weekly "expired" repeat after the first one. | Use the key `ItemID + Threshold` for 90/60/30/7/Notice, and `ItemID + "EXPIRED" + ISO week` for the weekly repeat. | AR-41 |
| R10 | Technology §5.3 | `EndOfSupportDate` appears only in a view and in Power BI. No one is told when a component is about to go out of support. | Add EoS ≤ 180 days and ≤ 90 days to F5 (weekly digest), and a monthly email to `TechOwner`. Do not add it to the daily flow. | AR-45 |
| R11 | JML §12.3 | "Orphaned owner" in Power BI is not possible with the SharePoint connector, because it cannot see whether an Entra account is disabled. | Add **F6 Monthly Owner Check** using the Office 365 Users connector (standard): for each distinct owner, call *Get user profile (V2)*. When the lookup fails or `accountEnabled = false`, set an `OwnerIssue` flag and notify the Unit Head. Power BI reads the flag. | AR-46 |
| R12 | Map list §5.5 | `Title` is required and unique, but F4 sets it **after** the item is saved. The user has to type something, and a duplicate pair is only found when the flow fails. | Make `Title` not required (hide it in the form), let F4 build `{AppID}-{TechID}`. If a duplicate exists, F4 deletes the new row and tells the creator. Alternative: use Power Apps list form customization later (§13 roadmap). | AR-44 |
| R13 | Power BI §9.2 | `TODAY()` in the Power BI service is **UTC**. Between 00:00 and 07:00 Bangkok time, measures are one day off. T9 tests this but the DAX does not handle it. | Use `VAR _Today = DATEVALUE(UTCNOW() + 7/24)` in measures, or a `[Today BKK]` measure that all date logic uses. | AR-52 |
| R14 | Notifications §7, O2 | Posting to Teams as the service account needs a Teams license and channel membership for that account. Email needs a licensed mailbox. | Add these to O2. Post to Teams as **Flow bot** where possible, so the service account does not need Teams usage. | AR-04 |

### 2.3 Low / clarifications

| # | Finding | Recommendation |
|---|---|---|
| R15 | `AutoRenew = Yes` items get the same alerts as manual renewals. | Keep the alerts (auto-renewal still needs a decision before the notice deadline). Change the message wording to "Auto-renews on … — act before … to cancel or change". |
| R16 | Lookup threshold (§11): Applications already has 2 Person columns, 1 Lookup, and multi-choice. Views can reach the 12-lookup limit if columns are added later. | Keep a "max 8 lookup/person columns per view" rule in the admin runbook. |
| R17 | Design §10 refers to **JSM** for support tickets, but the CSE operating model uses Jira Software only. | Confirm in O7 which Jira instance gets the App ID field: SCBX Support JSM, CSE Jira Software, or both. Both can use the same App ID list. |
| R18 | Power BI viewers need Pro licenses unless the workspace is on Premium or Fabric F64+ capacity. | Count viewers in O1. If most are managers without Pro, consider sharing a Teams tab with the Lists views plus a few Pro viewers. |
| R19 | 3-week plan does not show the dependency on O1/O2 (service account provisioning often takes 1–2 weeks). | Start O1–O8 in Week 0 and build lists while the service account is in progress (§4). |
| R20 | The design has no definition of "Critical". | O6 is correct. Until it closes, import criticality as given by owners and mark it `Unconfirmed` in Remarks. |

### 2.4 What the design does well (keep)

- Licenses link to **Technology**, with application impact derived through the map. One relationship is kept in one place.
- **Renewals create a new record** linked by `RenewedBy`, so contract history is kept.
- **Config list** for thresholds and recipients, so flows are not edited for routine changes.
- **Exit criteria** (§13) stop scope creep toward a full CMDB.
- Service-account ownership, failure alerts, and a Power Platform solution for ALM.

---

## 3. Decisions Needed Before Build (Gate G0)

These come from design §16, plus O8 from this review. Build tasks that depend on them are marked in §5.

| # | Decision / prerequisite | Owner | Blocks | Target |
|---|---|---|---|---|
| O1 | Power Automate (standard) and Power BI Pro / capacity entitlements confirmed; viewer count | M365 Admin | AR-5x (report), go-live | End W0 |
| O2 | Service account `svc-appregistry` provisioned: licensed mailbox, Teams (R14), MFA / Conditional Access approach | IAM | AR-4x (flows) | End W1 |
| O3 | Data classification and sensitivity label confirmed | Security | AR-11 | End W0 |
| O4 | Cost data Option A or B (R5) | CCoE Lead / Procurement | AR-13 | End W0 |
| O5 | Source and owner of initial license data | Procurement | AR-33 | End W1 |
| O6 | Criticality definitions aligned with BIA / IT risk standard | CCoE / Risk | AR-32 (final values) | End W2 |
| O7 | Which Jira instance(s) carry the App ID field (R17) | Support Lead / CSE Team Lead | AR-61 | End W2 |
| **O8** | **Registry is the CSE application register. Registry owns expiry reminders, and Jira lifecycle Tasks are only for CSE work (R3)** | CSE Team Lead | AR-41, AR-61 | End W0 |

---

## 4. Plan Overview

### 4.1 Phases

| Phase | Weeks | Goal | Exit gate |
|---|---|---|---|
| **P0 — Prepare** | W0 | Decisions, accounts, data request sent | **G0:** O1, O3, O4, O8 closed; O2 in progress |
| **P1 — Foundation** | W1 | Site, groups, all lists, views, forms | **G1:** Lists reviewed by CCoE; test data entered by hand |
| **P2 — Data** | W1–W3 | Clean, load, and validate initial data | **G2:** 50 apps loaded, ≥ 80% completeness, licenses loaded |
| **P3 — Automate** | W2–W3 | Flows F1–F6 in test mode | **G3:** T1–T6 and new tests pass with notifications to CCoE only |
| **P4 — Report** | W3–W4 | Power BI dataset and 5 pages | **G4:** Counts match lists (T9) |
| **P5 — Validate & go live** | W4–W5 | UAT, security review, switch flows to live recipients | **G5:** UAT and security sign-off |
| **P6 — Hypercare** | W5–W6 | Watch runs, fix issues, hand over to BAU | **G6:** 2 weeks with no failed runs; runbook accepted |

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
    Flows F1-F6 (test mode)            :p3, after p1, 8d
    section P4 Report
    Power BI dataset and pages         :p4, after p2b, 5d
    section P5 Validate
    UAT, security review, go-live      :p5, after p4, 5d
    section P6 Hypercare
    Hypercare and handover             :p6, after p5, 10d
```

Dates are indicative, starting Monday 7 Dec 2026. Shift them to your actual start. Leave buffer for the year-end holidays.

**Critical path:** O2 service account → flows F1/F4 → test run → UAT. Data collection from owners is the second longest path. Send the template in W0 (AR-31).

### 4.3 Effort summary

| Epic | Person-days | Main role |
|---|---:|---|
| E0 Prepare & decide | 2.5 | CCoE Lead |
| E1 Foundation (site, security, lists) | 4.5 | Registry Admin / M365 builder |
| E2 User experience (views, formatting, forms) | 2.5 | M365 builder |
| E3 Data collection & load | 5.5 | Registry Admin + owners |
| E4 Automation (F1–F6) | 8.0 | Power Automate builder |
| E5 Reporting (Power BI) | 4.5 | Power BI builder |
| E6 Integration & alignment | 1.0 | CSE Team Lead |
| E7 Test, security & go-live | 3.5 | Registry Admin + QA |
| E8 Hypercare & handover | 1.5 | Registry Admin |
| **Total** | **≈ 33.5** | |

Estimates are for builder effort only. They do not include owners' time to fill in data (about 0.5 hour per application).

---

## 5. Work Breakdown

Each task follows the CSE Jira model: one **Epic** per section below, one **Task** per row, **Domain = Internal Improvement** (Improvement Area: Solution Ownership), and effort in person-days (no story points). IDs `AR-xx` are working IDs. Replace them with Jira keys when created.

Roles: **RA** = CCoE Registry Admin, **MB** = M365 / Lists builder, **PA** = Power Automate builder, **BI** = Power BI builder, **SEC** = Security, **M365** = M365 / Power Platform Admin, **IAM** = Identity team, **PROC** = Procurement, **AO** = Application Owners.

### E0 — Prepare & Decide

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-01 | Kick-off: confirm scope, roles, RACI (design §12.1), and this plan with CCoE Lead | RA | 0.5 | — | Plan approved; named Registry Admins (2–3) |
| AR-02 | Drive decisions O1, O3, O4, O6, O8 to closure; record in the design v0.2 | RA | 1.0 | AR-01 | Each decision recorded with owner and date |
| AR-03 | Align with CSE Jira Operating Model: registry = application register; reminder ownership (R3) | CSE Team Lead | 0.5 | AR-02 (O8) | Jira model §5.2 and §14.3 updated to point to the registry |
| AR-04 | Request service account `svc-appregistry` with mailbox, Teams, Power Automate, Power BI (if needed), CA/MFA approach (O2, R14) | RA → IAM | 0.5 | AR-01 | Account can sign in to SharePoint, Outlook, Power Automate; Conditional Access approved by Security |

### E1 — Foundation: Site, Security, Lists

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-10 | Create Entra ID security groups: `AppReg-Admins`, `AppReg-Contributors`, `AppReg-Readers`, `AppReg-Finance` | IAM | 0.5 | AR-01 | Groups exist with initial members |
| AR-11 | Create private site `SCBX-AppRegistry`; disable external sharing; apply sensitivity label; map groups to site permissions (design §8.1) | MB | 0.5 | AR-10, O3 | Reader cannot edit (pre-check for T7); label shown on site |
| AR-12 | Create lists `Applications`, `Technology`, `Licenses & Contracts`, `App-Technology Map` with columns per design §5.2–5.5, **with review changes**: drop `DaysToExpiry` (R1); add calculated `NoticeDeadline = ExpiryDate − NoticePeriodDays` (R2); `ExpiryBand` kept as flow-written; versioning 500 major versions | MB | 2.0 | AR-11 | Internal names match design exactly; required fields enforced; unique + indexed on `AppID`, `TechID`, `LicenseID`; `ExpiryDate` indexed |
| AR-13 | Create `License_Financials` with broken inheritance (Finance + Admins only), or drop cost fields (per O4, R5) | MB | 0.5 | AR-12, O4 | Contributor account cannot open `License_Financials` |
| AR-14 | Create `Ref_Vendors`, `Ref_Units`, `Config`, `Notification_Log` (Log: Edit for service account only; Read for Admins) | MB | 0.5 | AR-11 | `Config` seeded: `ExpiryThresholds=90,60,30,7`, `NoticeBufferDays=30`, `EscalationDL`, `AlertsChannelId`, ID counters |
| AR-15 | Restrict delete to Admins (custom permission level "Contribute without delete" for Contributors) | MB | 0.5 | AR-11 | Contributor cannot delete; can set Lifecycle = Retired |

### E2 — User Experience

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-20 | Build views per design §6.1. Licenses "Expiring ≤ 90 days" uses `ExpiryDate ≤ [Today]+90` (no stored days) | MB | 1.0 | AR-12 | All 9 views return expected rows on test data |
| AR-21 | Add views: Licenses **"Notice deadline ≤ 60 days"** (`NoticeDeadline ≤ [Today]+60`); Applications **"Owner issue"** (R11) | MB | 0.25 | AR-12 | Views return expected rows |
| AR-22 | JSON column formatting for `ExpiryBand`, `Criticality`, `RenewalStatus` | MB | 0.5 | AR-12 | Colours match design §6.2 in light and dark themes |
| AR-23 | Conditional form fields (RTO/RPO when Critical/High, RetirementDate when Retiring); hide system fields (`Completeness`, `ExpiryBand`, Map `Title`) | MB | 0.5 | AR-12 | Form shows and hides fields correctly |
| AR-24 | Teams tab (Lists + Power BI) in CCoE channel; "Application not listed?" link on Confluence / JSM portal | RA | 0.25 | AR-20 | Tabs visible to channel members |

### E3 — Data Collection & Load

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-30 | Build Excel collection template per design Appendix A, with drop-downs from Appendix B, plus `NoticePeriodDays` and `AutoRenew` | RA | 0.5 | — | Template validated; dates `yyyy-mm-dd` |
| AR-31 | Send the template to the SCBX Port app list owners and Procurement (W0, so collection runs in parallel with build) | RA | 0.25 | AR-30 | Sent with deadline; tracker of returns |
| AR-32 | Clean application data: de-duplicate, assign `APP-###`, resolve owner emails to Entra users, mark unconfirmed criticality (R20) | RA | 1.5 | AR-31 | 50 apps; every owner resolves to an active Entra user |
| AR-33 | Collect and clean technology and license data; assign `TEC-###`, `LIC-###`; build App-Tech map rows | RA + PROC | 1.5 | AR-31, O5 | Each license has a Technology (except Domain / Cloud Commitment); map has no duplicate pairs |
| AR-34 | Import in order: Ref lists → Technology → Applications → Licenses → Map (grid paste or import flow); set `Config` counters to the highest imported ID (R4) | RA | 1.0 | AR-12–14, AR-32, AR-33 | Row counts match source; lookups resolve; no import errors |
| AR-35 | Validation pass: completeness report, owners confirm their records (soft launch of the review process) | RA + AO | 0.75 | AR-34, AR-44 | Average completeness ≥ 80%; list of gaps sent to owners |

### E4 — Automation (Power Automate)

Common to all flows: built in a Power Platform **solution**; owned by `svc-appregistry` with an Admin co-owner; time zone SE Asia Standard Time; Config values read at start; a **Scope + "run after failed"** block posts failures to CCoE Registry Alerts. **Test mode**: a `Config` key `NotifyMode=Test` sends all mail to the CCoE DL only.

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-40 | Flow scaffolding: solution, connection references, environment variables, error-handling template, `NotifyMode` switch | PA | 0.5 | AR-04, AR-14 | Template flow fails on purpose and posts an alert |
| AR-41 | **F1 Daily Expiry**: OData filter `ExpiryDate le Today+max(90, NoticePeriodDays+buffer)`; compute band; **write `ExpiryBand` only on change** (R1); set Renewal Planning at first alert; set **Expired** (R8); notice-deadline alert (R2); dedup keys incl. weekly expired key (R9); resolve impacted apps; recipient matrix per design §7.1; write log | PA | 3.0 | AR-40, AR-34 | T1–T5, T10–T13 pass; ≤ 1 list write per item per band change |
| AR-42 | F1 notification content: email HTML + Teams adaptive card per design §7.6; auto-renew wording (R15); link to item | PA | 0.5 | AR-41 | Reviewed by CCoE Lead; renders in Outlook desktop + mobile |
| AR-43 | **F2 Weekly Review Reminder** (Mon 09:00) with escalation to Unit Head at +30 days overdue | PA | 0.75 | AR-40 | T6, T14 pass |
| AR-44 | **F4 (+F3 merged) Record Maintenance** per list: ID assignment with **concurrency = 1** (R4); `NextReviewDate = LastReviewDate + 365` using *Get changes* (R6); Completeness written only on change (R7); Map Title + duplicate handling (R12); trigger condition excludes service account | PA | 1.5 | AR-40 | T15–T17 pass; no self-trigger loops in 50 test edits |
| AR-45 | **F5 Weekly CCoE Digest** (Mon 09:30): expiring 30/90, expired, reviews overdue, completeness < 80%, **EoS ≤ 180 days** (R10) | PA | 0.75 | AR-41, AR-43 | Digest matches list views on the same day |
| AR-46 | **F6 Monthly Owner Check** (1st Monday): verify each owner in Entra via Office 365 Users; set `OwnerIssue`; notify Unit Head (R11) | PA | 0.75 | AR-40 | T18 passes with a disabled test user |
| AR-47 | **F7 Monthly Backup Export**: CSV of all lists to a restricted library, retain 12 months (design §11) | PA | 0.25 | AR-40 | CSV opens and row counts match |

### E5 — Reporting (Power BI)

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-50 | Workspace `CCoE – App Registry` with group access; dataset on SharePoint Online List connector 2.0, service-account credentials | BI | 0.5 | O1, AR-34 | Refresh succeeds |
| AR-51 | Model: star schema (design §9.1); expand Person columns to email / display name; Date table; bridge on Map | BI | 1.0 | AR-50 | Relationships validated; no many-to-many ambiguity |
| AR-52 | Measures per design §9.2 using **Bangkok `[Today]`** (R13); add `Notice Deadline ≤ 60d`, `Owner Issues` | BI | 0.75 | AR-51 | T9 passes when tested at 06:30 Bangkok time |
| AR-53 | Pages 1–5 per design §9.3 (Portfolio, License & Expiry, Impact Analysis, Governance Health, App Detail drill-through) | BI | 1.75 | AR-52 | CCoE Lead review; Impact page shows all apps for a selected license |
| AR-54 | Scheduled refresh daily 09:00 (after F1); refresh failure alerts to Admins | BI | 0.5 | AR-53 | 3 consecutive successful refreshes |

### E6 — Integration & Alignment

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-60 | Publish App ID list (`AppID – Name`) as a view / CSV for Jira field maintenance | RA | 0.25 | AR-34 | View exists; export documented in runbook |
| AR-61 | Configure **SCBX App ID** field in the agreed Jira instance(s) (O7) and seed the CSE Jira **Application** field from the registry (R3, R17) | Jira Admin | 0.5 | AR-60, O7, O8 | Field values match active registry apps |
| AR-62 | Agree monthly process: Registry Admin updates Jira field values when apps are added or retired | RA | 0.25 | AR-61 | Step added to runbook (AR-81) |

### E7 — Test, Security Review & Go-Live

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-70 | Execute test cases T1–T9 (design §14.1) and T10–T18 (§6) in test mode | RA / QA | 1.5 | E4, E5 | All pass, or defects logged with owner |
| AR-71 | Security review: permissions matrix, financials isolation, label, external sharing, service-account CA, no secrets in data | SEC | 0.5 | AR-13, AR-15 | Security sign-off recorded |
| AR-72 | UAT with 5–10 owners (one per owning unit, include one renewal owner and Procurement) | RA + AO | 0.75 | AR-70 | ≥ 80% of UAT users confirm records without help; issues triaged |
| AR-73 | Go-live: switch `NotifyMode=Live`; announcement email + 1-page user guide; first review cycle starts | RA | 0.5 | AR-71, AR-72 | First live F1 run succeeds; announcement sent |
| AR-74 | Update design doc to v0.2 with review changes R1–R20 and closed decisions | RA | 0.25 | AR-02 | v0.2 merged to `main` |

### E8 — Hypercare & Handover

| ID | Task | Role | PD | Depends | Acceptance criteria |
|---|---|---|---:|---|---|
| AR-80 | Two weeks of hypercare: daily check of flow run history and log; fix defects | RA / PA | 0.75 | AR-73 | No unresolved P1/P2 defects |
| AR-81 | Admin runbook: adding choice values, changing thresholds in Config, restoring items, re-pointing connections, lookup-per-view rule (R16), monthly Jira sync, quarterly DQ review | RA | 0.5 | AR-80 | Second Admin completes a restore and a threshold change using only the runbook |
| AR-82 | Handover to BAU governance cadence (design §12.2); first quarterly data quality review booked | RA | 0.25 | AR-81 | Cadence in CCoE calendar |

---

## 6. Additional Test Cases

These add to design §14.1 (T1–T9) and cover the review changes.

| # | Test | Expected result | Covers |
|---|---|---|---|
| T10 | License with `NoticePeriodDays = 120`, expiry in 150 days | Notice-deadline alert sent once (at `ExpiryDate − 150`) | R2 |
| T11 | F1 runs for 10 consecutive days on a license that stays in the same band | Exactly 0 new versions after the first band write | R1 |
| T12 | Expired license, status not changed, run over 3 Mondays | 3 weekly notifications, each logged with a different week key; status = Expired | R8, R9 |
| T13 | License `AutoRenew = Yes`, 60 days to expiry | Message uses the auto-renew wording | R15 |
| T14 | Application review overdue by 31 days | Unit Head is CC'd; app appears in digest | F2 |
| T15 | 10 applications created within 1 minute (bulk) | 10 distinct, sequential `APP-###` IDs | R4 |
| T16 | Owner edits only `LastReviewDate` | `NextReviewDate` = +365; one extra version only | R6, R7 |
| T17 | Duplicate App–Tech map row created | Row removed; creator notified; no flow failure alert | R12 |
| T18 | Technical Owner account disabled in Entra (test user) | F6 sets `OwnerIssue`; Unit Head notified; Power BI shows it | R11 |

---

## 7. Risks Specific to Implementation

| Risk | Impact | Mitigation |
|---|---|---|
| Service account provisioning is slow (O2) | Flows can't be built under the right owner; go-live slips | Request in W0. Build flows under an Admin account inside the solution, then **re-point connection references** to the service account (5-minute change, not a rebuild) |
| Owners don't return data in time | Registry launches incomplete | Pre-fill from the existing SCBX Port list; owners only confirm. Escalate via Unit Heads at W2 |
| License data scattered across Procurement and owners | Low expiry coverage at launch | Load certificates and top-20 contracts by value first; others in a second wave after go-live |
| Year-end holidays fall in the plan window | Reduced availability for UAT | Run UAT in the first full week of January if the start date slips past 7 Dec |
| Duplicate reminders from Jira and the registry (R3) | Notification fatigue; owners ignore both | Close O8 and update the Jira model before F1 goes live |

---

## 8. Definition of Done (Project)

- All AR tasks Done, or explicitly deferred with an owner.
- Test cases T1–T18 passed in test mode, and T1/T4/T9 re-checked after go-live.
- Security and UAT sign-off recorded.
- Design v0.2 and the admin runbook merged in this repository.
- Two weeks of hypercare with no failed flow runs left unexplained.
- CSE Jira operating model updated to point to the registry as the application register.
