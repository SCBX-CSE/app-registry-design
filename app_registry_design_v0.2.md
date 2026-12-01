# SCBX Application & Technology Registry — Solution Design

| Item | Detail |
|---|---|
| Document | Solution Design — SCBX Application & Technology Registry (M365 option) |
| Version | 0.2 (Draft for review) |
| Date | 29 Nov 2026 |
| Author | THANAWAT MANOLAMAI — CCoE Migration |
| Reviewers | CCoE Lead, Security, M365/Power Platform Admin, Procurement |
| Status | Draft |
| Previous version | [v0.1](app_registry_design_v0.1.md) (24 Nov 2026). Changes from v0.1 are listed in [Appendix C](#appendix-c--changes-from-v01) |
| Implementation plan | [`app_registry_implementation_breakdown_v0.2.md`](app_registry_implementation_breakdown_v0.2.md) |
| Build assets | [`implementation/`](implementation/README.md): provisioning script, data template and import, flow build sheets, Power BI content |

> **Platform decision (O9, closed 29 Nov 2026): Microsoft 365.** Everyone in the organization already uses M365, and Lists, Power Automate, and Power BI are confirmed in the SCBX subscription. JSM Assets was considered and not selected (§13.1).

---

## 1. Purpose

This document describes a lightweight registry for SCBX internal applications, their technology components, and software licenses/contracts. It covers expiry tracking and notifications.

The solution uses **Microsoft Lists (SharePoint Online)**, **Power Automate**, and **Power BI**. This avoids deploying and operating a dedicated CMDB server, so there is no OS or middleware patching and no VA remediation for SCBX to own.

The registry is also the **application register** referred to in the CSE Jira Operating Model (§5.2). It is the master list for the Jira **Application** field (see §10).

## 2. Scope

### 2.1 In scope

- Inventory of about 50 SCBX internal applications (SCBX Port scope only)
- Application ownership, criticality, lifecycle, hosting, and resilience attributes
- Technology components used by applications (software, platforms, SaaS)
- Licenses, subscriptions, support contracts, certificates, and other expirable items
- Many-to-many mapping between applications and technology/licenses
- Automated expiry and notice-deadline notifications, end-of-support alerts, and annual application review reminders
- Owner validity checks (leavers)
- Management dashboard in Power BI

### 2.2 Out of scope

| Item | Owner / System |
|---|---|
| Incidents, service requests, SLA, support workflow | Jira Service Management (JSM) — SCBX Support team |
| CSE team work tracking (TDS, environment requests, ownership tasks) | CSE Jira Software project — references the registry by App ID |
| Subsidiary applications and ITSM | Subsidiary ServiceNow instances |
| Automated discovery of infrastructure/cloud resources | Not in v1 (see §13 Future roadmap) |
| Procurement purchase orders and payments | Procurement / ERP |
| Cost optimization analysis | Not in scope |

### 2.3 Design principles

1. **Single source of truth.** Each record has exactly one master system. The registry stores references (IDs, URLs) to other systems instead of copying their data.
2. **One reminder source.** Expiry and review reminders come from the registry only. Other tools (for example CSE Jira) do not send their own reminders for the same dates.
3. **Minimum viable metadata.** Keep mandatory fields to the minimum needed for governance.
4. **No infrastructure to operate.** Use only SaaS services that SCBX already has.
5. **Standard connectors only** in v1, to stay within Microsoft 365–included Power Platform rights. This must be confirmed against the SCBX agreement.
6. **Write only on change.** Automation updates a record only when a value actually changes, so version history keeps human changes (see §8.2).
7. **Exit-ready.** Use stable IDs and a flat structure so the data can migrate to Dataverse, JSM Assets, or iTop later.

---

## 3. Assumptions & Constraints

| # | Assumption / Constraint |
|---|---|
| A1 | SCBX users have Microsoft 365 licenses that include SharePoint Online, Teams, Outlook, and Power Automate for standard connectors. |
| A2 | Power BI Pro (or equivalent) is available for the report author and **every viewer**, or the report is published to a Fabric capacity of F64 or higher. Microsoft 365 E5 includes Power BI Pro. The number of viewers is confirmed in O1. |
| A3 | Data volume is small (about 50 applications, fewer than 500 technology items, fewer than 500 licenses). |
| A4 | Registry data is classified as **Internal / Confidential** and contains no customer personal data. |
| A5 | Application owners are named Entra ID users. Group mailboxes are used for team ownership. |
| A6 | Business criticality uses the SCBX BIA / IT risk definitions once O6 is closed. Until then, values supplied by owners are loaded and marked as unconfirmed (§5.2 `CriticalityConfirmed`). |
| C1 | No premium connectors and no Dataverse in v1. |
| C2 | Flows run under a **service account**, not a personal account, so that they survive staff changes. The service account needs a licensed mailbox and a Teams license, and must be a member of the alerts team (O2). |

---

## 4. Solution Architecture

### 4.1 Logical architecture

```mermaid
flowchart LR
    subgraph Users
        AO[Application Owners]
        CCOE[CCoE Registry Admin]
        MGMT[Management / Viewers]
        LO[License / Renewal Owners]
        FIN[Procurement / Finance]
    end

    subgraph M365["Microsoft 365 Tenant"]
        subgraph SPO["SharePoint Site: SCBX-AppRegistry"]
            L1[(Applications)]
            L2[(Technology)]
            L3[(Licenses & Contracts)]
            L4[(App-Technology Map)]
            L6[(License_Financials<br/>restricted)]
            L5[(Notification Log)]
            REF[(Reference & Config Lists)]
            BK[(Backup Library<br/>restricted)]
        end
        PA[Power Automate<br/>Scheduled & Triggered Flows]
        TEAMS[Teams Channel<br/>CCoE Registry Alerts]
        OUT[Outlook Email]
        ENTRA[Entra ID<br/>Office 365 Users]
    end

    PBI[Power BI Report<br/>SCBX App & Tech Portfolio]
    JIRA[Jira: SCBX Support JSM<br/>and CSE Jira Software]

    AO -->|maintain| L1
    CCOE -->|administer| SPO
    LO -->|maintain| L3
    FIN -->|maintain| L6
    PA -->|read| L1 & L2 & L3 & L4
    PA -->|write on change| L1 & L2 & L3
    PA -->|write| L5 & BK
    PA -->|check owners| ENTRA
    PA --> TEAMS
    PA --> OUT
    SPO -->|SharePoint Online List connector<br/>scheduled refresh| PBI
    MGMT --> PBI
    JIRA -. App ID reference only .-> L1
```

### 4.2 Component summary

| Component | Role | Notes |
|---|---|---|
| SharePoint Online site `SCBX-AppRegistry` | Hosts all lists. Acts as the security boundary. | Private site, not Teams-connected, or a dedicated private channel |
| Microsoft Lists | System of record | Version history enabled on all lists (§8.2) |
| Power Automate | Expiry and notice notifications, review reminders, ID generation, owner checks, backup | Standard connectors only. Flows F1, F2, F4–F7 (§7) |
| Teams + Outlook | Notification channels | Adaptive card or post in a CCoE channel, plus email to owners |
| Power BI | Dashboards and governance KPIs | Import mode with scheduled refresh |
| Jira (JSM and CSE Jira Software) | Support tickets and CSE work items | Use an App ID field whose values come from the registry (§10) |

---

## 5. Data Model

### 5.1 Entity relationship

```mermaid
erDiagram
    APPLICATION ||--o{ APP_TECH_MAP : uses
    TECHNOLOGY  ||--o{ APP_TECH_MAP : "used by"
    TECHNOLOGY  ||--o{ LICENSE : "covered by"
    VENDOR      ||--o{ TECHNOLOGY : supplies
    VENDOR      ||--o{ LICENSE : issues
    LICENSE     ||--o| LICENSE_FINANCIALS : "cost of"
    LICENSE     ||--o{ NOTIFICATION_LOG : triggers
    APPLICATION ||--o{ NOTIFICATION_LOG : triggers
    TECHNOLOGY  ||--o{ NOTIFICATION_LOG : triggers

    APPLICATION {
        string AppID PK
        string AppName
        person BusinessOwner
        person TechnicalOwner
        choice Criticality
        choice Lifecycle
        date NextReviewDate
        bool OwnerIssue
    }
    TECHNOLOGY {
        string TechID PK
        string ProductName
        choice TechType
        string Version
        date EndOfSupportDate
        bool OwnerIssue
    }
    LICENSE {
        string LicenseID PK
        lookup Technology
        choice ItemType
        date ExpiryDate
        number NoticePeriodDays
        date NoticeDeadline
        person RenewalOwner
        choice RenewalStatus
        choice ExpiryBand
    }
    LICENSE_FINANCIALS {
        string LicenseID FK
        currency AnnualCost
        url ContractDoc
    }
    APP_TECH_MAP {
        lookup Application
        lookup Technology
        choice Environment
    }
    VENDOR {
        string VendorName PK
        string AccountManager
    }
    NOTIFICATION_LOG {
        string LogKey
        string ItemID
        string Threshold
        datetime SentOn
    }
```

> **Design decision:** Licenses link to **Technology**, not directly to Applications. Application impact is derived through `App-Technology Map`. This avoids maintaining the same relationship in two places.
>
> **Exception:** application-specific contracts, such as a vendor maintenance contract for one application, use the optional `Related Application` lookup on the License list.

### 5.2 List: `Applications`

| Column (internal name) | Display name | Type | Req. | Values / Rule |
|---|---|---|:-:|---|
| `AppID` | App ID | Single line text (**enforce unique values**, indexed) | ✔ | `APP-###`, generated by F4 when blank (§7.4) |
| `Title` | Application Name | Single line text | ✔ | |
| `Description` | Description | Multiple lines (plain) | ✔ | 1–3 sentences on business purpose |
| `BusinessOwner` | Business Owner | Person | ✔ | |
| `TechnicalOwner` | Technical Owner | Person | ✔ | |
| `SupportGroup` | Support Group | Choice | ✔ | Matches the JSM team / queue |
| `OwningUnit` | Owning SCBX Unit | Lookup → `Ref_Units` | ✔ | |
| `Criticality` | Business Criticality | Choice | ✔ | Critical / High / Medium / Low |
| `CriticalityConfirmed` | Criticality Confirmed | Yes/No | | Default No. Set to Yes when confirmed against the BIA definitions (O6) |
| `Lifecycle` | Lifecycle Status | Choice | ✔ | Planned / In Development / Production / Retiring / Retired |
| `HostingModel` | Hosting Model | Choice | ✔ | Azure / AWS / GCP / On-Premises / SaaS / Hybrid |
| `CloudAccountRef` | Subscription / Account / Project | Single line text | | e.g. Azure subscription name or ID |
| `DataClassification` | Data Classification | Choice | ✔ | Per SCBX data classification standard |
| `InternetFacing` | Internet Facing | Yes/No | ✔ | |
| `RTO` | RTO (hours) | Number | Critical/High | |
| `RPO` | RPO (hours) | Number | Critical/High | |
| `DRAvailable` | DR in Place | Choice | | Yes / No / Partial / N/A |
| `ConsumingEntities` | Consuming Entities | Choice (multi) | | SCBX, subsidiaries |
| `RepoURL` | Source Repository | Hyperlink | | |
| `DocURL` | Architecture Doc | Hyperlink | | Confluence / SharePoint |
| `GoLiveDate` | Go-Live Date | Date | | |
| `RetirementDate` | Planned Retirement | Date | Retiring | |
| `LastReviewDate` | Last Reviewed | Date | ✔ | Set when the owner confirms the record |
| `NextReviewDate` | Next Review Due | Date | ✔ | `LastReviewDate + 365`, set by F4 |
| `Completeness` | Record Completeness % | Number | | Set by F4, written only when the value changes (§7.4) |
| `OwnerIssue` | Owner Issue | Yes/No | | Set by F6 when an owner is disabled or not found in Entra ID (§7.6) |
| `OwnerIssueNote` | Owner Issue Detail | Single line text | | Set by F6, e.g. "TechnicalOwner disabled" |
| `Remarks` | Remarks | Multiple lines | | |

### 5.3 List: `Technology`

| Column | Type | Req. | Values / Rule |
|---|---|:-:|---|
| `TechID` | Text (**enforce unique values**, indexed) | ✔ | `TEC-###` |
| `Title` (Product Name) | Text | ✔ | e.g. *Red Hat Enterprise Linux* |
| `Vendor` | Lookup → `Ref_Vendors` | ✔ | |
| `TechType` | Choice | ✔ | Operating System / Database / Middleware / Security / Monitoring / Network Appliance / SaaS / PaaS Service / Library-Framework / Other |
| `Version` | Text | | |
| `EndOfSupportDate` | Date | | Vendor end of support or extended support. Drives EoS alerts (§7.5, §7.6) |
| `TechOwner` | Person / Group | ✔ | Platform or technology owner |
| `Standard` | Choice | | Approved / Tolerated / Deprecated / Prohibited |
| `OwnerIssue` | Yes/No | | Set by F6 |
| `Remarks` | Multiple lines | | |

### 5.4 List: `Licenses & Contracts` (expirable items)

| Column | Type | Req. | Values / Rule |
|---|---|:-:|---|
| `LicenseID` | Text (**enforce unique values**, indexed) | ✔ | `LIC-###` |
| `Title` | Text | ✔ | Short name, e.g. *RHEL Subscription FY2027* |
| `ItemType` | Choice | ✔ | Software License / SaaS Subscription / Support & Maintenance / SSL-TLS Certificate / Domain / Hardware Warranty / Cloud Commitment / Other |
| `Technology` | Lookup → `Technology` | | Required except for Domain and Cloud Commitment |
| `RelatedApplication` | Lookup (multi) → `Applications` | | Only for application-specific contracts |
| `Vendor` | Lookup → `Ref_Vendors` | ✔ | |
| `LicenseModel` | Choice | | Perpetual / Subscription / Per-core / Per-user / Enterprise / Other |
| `Quantity` | Number | | |
| `StartDate` | Date | ✔ | |
| `ExpiryDate` | Date (indexed) | ✔ | Perpetual licenses: use the support end date |
| `NoticePeriodDays` | Number | ✔ | Default 90. Vendor cancellation or notice requirement. Use 0 when there is none (e.g. certificates) |
| `NoticeDeadline` | Calculated (Date) | | `=[ExpiryDate]-[NoticePeriodDays]`. Last day to cancel, change, or renegotiate. Used by views. Flows and Power BI calculate the same value from the two source columns |
| `AutoRenew` | Yes/No | ✔ | |
| `ContractRef` | Text | | PO / contract number (not sensitive) |
| `LicenseOwner` | Person | ✔ | Accountable owner |
| `RenewalOwner` | Person | ✔ | Executes the renewal |
| `RenewalStatus` | Choice | ✔ | Active / Renewal Planning / Renewal In Progress / Renewed / Will Not Renew / Expired. F1 sets Renewal Planning and Expired automatically (§7.1) |
| `ExpiryBand` | Choice | | Healthy / ≤90 / ≤60 / ≤30 / ≤7 / Expired. Set by F1 **only when the band changes** |
| `RenewedBy` | Lookup → `Licenses & Contracts` | | Points to the successor record when renewed |
| `Remarks` | Multiple lines | | |

> **No stored days-to-expiry.** v0.1 stored `DaysToExpiry` and updated it daily. This created a new version of every record every day and pushed human changes out of version history. Views use `[Today]` filters on `ExpiryDate` and `NoticeDeadline` instead, and Power BI calculates days to expiry itself.
>
> **Cost and contract documents** are not stored in this list. They are in the restricted `License_Financials` list (§5.6, §8.3).
>
> **Renewal handling:** do not overwrite `ExpiryDate` on renewal. Create a new record for the new term, set the old record to `Renewed`, and link the two with `RenewedBy`. This keeps the contract history auditable.

### 5.5 List: `App-Technology Map`

| Column | Type | Req. | Notes |
|---|---|:-:|---|
| `Title` | Text (indexed) | — | **Not required and hidden on the form.** F4 sets it to `{AppID}-{TechID}` and removes duplicates. Not enforced as unique, so that two rows saved before F4 runs don't collide on a blank title |
| `Application` | Lookup → `Applications` (show `AppID`) | ✔ | |
| `Technology` | Lookup → `Technology` (show `TechID`) | ✔ | |
| `Environment` | Choice (multi) | | Prod / Non-Prod / DR |
| `UsageNote` | Text | | e.g. "Primary DB" |

If the pair already exists, F4 deletes the new row and tells the creator which row already exists (§7.4).

### 5.6 Reference and support lists

| List | Purpose | Key columns |
|---|---|---|
| `Ref_Vendors` | Vendor master | Vendor Name, Account Manager, Support Contact, Remarks |
| `Ref_Units` | SCBX organization units | Unit Name, Unit Head |
| `License_Financials` | **Restricted.** Cost and contract documents, one row per license (§8.3) | LicenseID (unique), AnnualCost (THB), ContractDoc (hyperlink to the restricted procurement library), Remarks |
| `Notification_Log` | Audit of sent notifications and duplicate prevention | **LogKey** (indexed, unique), ItemID, ItemType, Threshold, Recipients, SentOn, FlowRunID |
| `Config` | Thresholds, recipients, and counters without editing flows | `Title` (key), `ConfigValue`, `ConfigDescription` (see table below) |
| `Registry Backups` (library) | **Restricted.** Monthly CSV export (§7.7) | — |

**Config keys**

| Key | Initial value | Used by |
|---|---|---|
| `ExpiryThresholds` | `90,60,30,7` | F1 |
| `NoticeBufferDays` | `30` | F1 |
| `EscalationDL` | CCoE escalation DL | F1, F2 |
| `AlertsTeamId`, `AlertsChannelId` | CCoE Registry Alerts channel | All flows |
| `NotifyMode` | `Test` until go-live, then `Live` | All flows. `Test` sends every message to the CCoE DL only |
| `TestRecipient` | CCoE DL | All flows in test mode |
| `EoSThresholdsDays` | `180,90` | F5, F6 |
| `LastAppNo`, `LastTechNo`, `LastLicenseNo` | Highest number used (set by the import) | F4 |
| `SiteUrl` | Registry site URL | Item links in messages, Power BI |

### 5.7 ID and naming conventions

| Object | Format | Example |
|---|---|---|
| Application | `APP-###` | APP-001 |
| Technology | `TEC-###` | TEC-014 |
| License / Contract | `LIC-###` | LIC-027 |
| Map entry | `{AppID}-{TechID}` | APP-001-TEC-014 |
| Notification log key | `{ItemID}\|{Threshold}` or `{ItemID}\|EXPIRED\|W{Monday yyyy-MM-dd}` | LIC-027\|30, LIC-027\|EXPIRED\|W2027-01-04 |

IDs are **never reused**. Retired records keep their ID and are filtered out by views.

---

## 6. User Experience

### 6.1 Views

| List | View | Filter / Purpose |
|---|---|---|
| Applications | **All Active** (default) | `Lifecycle ≠ Retired` |
| Applications | **My Applications** | `BusinessOwner = [Me] OR TechnicalOwner = [Me]` |
| Applications | **Review Overdue** | `NextReviewDate < [Today]` |
| Applications | **Critical without DR/RTO** | `Criticality = Critical AND (DRAvailable ≠ Yes OR RTO empty)` |
| Applications | **Owner Issue** | `OwnerIssue = Yes` |
| Applications | **Criticality Unconfirmed** | `CriticalityConfirmed = No AND Lifecycle ≠ Retired` |
| Licenses | **Expiring ≤ 90 days** (default) | `ExpiryDate ≤ [Today]+90 AND RenewalStatus not in (Renewed, Will Not Renew)` |
| Licenses | **Notice deadline ≤ 60 days** | `NoticeDeadline ≤ [Today]+60 AND NoticeDeadline ≥ [Today] AND RenewalStatus not in (Renewed, Will Not Renew)` |
| Licenses | **My Renewals** | `RenewalOwner = [Me] OR LicenseOwner = [Me]` |
| Licenses | **Expired** | `ExpiryDate < [Today] AND RenewalStatus not in (Renewed, Will Not Renew)` |
| Licenses | **Calendar** | Calendar view on `ExpiryDate` |
| Technology | **End of Support ≤ 12 months** | `EndOfSupportDate ≤ [Today]+365` |

**Lookup rule:** a view may show at most **8** lookup, person, and managed-metadata columns in total. This keeps views well below the SharePoint lookup threshold of 12 when columns are added later.

### 6.2 Formatting

- Apply JSON column formatting to `ExpiryBand`, `Criticality`, and `RenewalStatus` (red / amber / yellow / green). Check that the colours work in light and dark themes.
- Configure list forms to show or hide conditional fields. For example, show `RTO`/`RPO` only when Criticality is Critical or High, and show `RetirementDate` only when Lifecycle is Retiring.
- Hide system-maintained fields on forms: `Completeness`, `ExpiryBand`, `OwnerIssue`, `OwnerIssueNote`, `NextReviewDate`, and the map list `Title`.

### 6.3 Entry points

- Pin the site to the CCoE Teams channel as a tab (Lists and Power BI).
- Link from JSM portal or Confluence: "Application not listed? Contact CCoE Registry Admin."

---

## 7. Automation (Power Automate)

| Flow | Purpose | Trigger |
|---|---|---|
| F1 | Daily expiry and notice evaluation and notification | Daily 08:00 |
| F2 | Annual application review reminder | Weekly, Monday 09:00 |
| F3 | *(Merged into F4 in v0.2)* | — |
| F4 | Record maintenance: IDs, next review date, completeness, map key | Item created or modified |
| F5 | Weekly CCoE digest | Weekly, Monday 09:30 |
| F6 | Monthly owner check and end-of-support notice | Monthly, first Monday 10:00 |
| F7 | Monthly backup export | Monthly, first day 06:00 |

All flows:
- Are owned by service account `svc-appregistry@…`, with a CCoE admin as co-owner
- Run in time zone **(UTC+07:00) Bangkok**
- Live in a **Power Platform solution** with connection references and environment variables, so connections can be re-pointed (for example, from a builder account to the service account) without rebuilding
- Read thresholds and recipients from `Config` at the start of each run
- Respect `NotifyMode`: in `Test`, every email and Teams post goes to `TestRecipient` only
- Wrap the main logic in a **Scope**, with a "run after failed / timed out" branch that posts the failure and run link to the CCoE Registry Alerts channel
- **Update a list item only when a value changes** (design principle 6)
- Post to Teams **as Flow bot** in the alerts channel

### 7.1 Flow F1 — Daily Expiry & Notice Evaluation

| Attribute | Value |
|---|---|
| Trigger | Recurrence — daily at 08:00 (UTC+7) |
| Source | All items in `Licenses & Contracts` where `RenewalStatus` not in (Renewed, Will Not Renew). Fewer than 500 items, so read them all with pagination on, and evaluate in the flow |
| Thresholds | **NOTICE** (see rule below), 90 / 60 / 30 / 7 days, and EXPIRED (read from `Config`) |

**Logic**

```mermaid
flowchart TD
    A[Recurrence 08:00] --> B[Read Config<br/>Get items: active licenses]
    B --> C{For each item}
    C --> D[Today = start of day Bangkok<br/>Days = ExpiryDate - Today<br/>DaysToNotice = NoticeDeadline - Today]
    D --> E[Band = Healthy / ≤90 / ≤60 / ≤30 / ≤7 / Expired]
    E --> F{Band or status<br/>needs to change?}
    F -- Yes --> G[Update item:<br/>ExpiryBand if changed<br/>Status → Renewal Planning at first alert if Active<br/>Status → Expired if Days less than 0]
    F -- No --> H
    G --> H{Which thresholds are due?<br/>NOTICE, 90, 60, 30, 7, EXPIRED}
    H -- none --> C
    H -- due --> I{LogKey already in<br/>Notification_Log?}
    I -- Yes --> C
    I -- No --> J[Resolve impacted apps<br/>License → Technology → Map → Applications<br/>plus RelatedApplication]
    J --> K[Build message: item, expiry date, notice deadline,<br/>days left, owners, impacted apps, critical flag,<br/>auto-renew wording]
    K --> L{Threshold}
    L -- NOTICE/90/60 --> M[Email RenewalOwner + LicenseOwner]
    L -- 30 --> N[Email owners + CC Technical Owners<br/>of impacted apps + Teams post]
    L -- 7/EXPIRED --> O[Email owners + Escalation DL<br/>+ Teams post with urgent flag]
    M & N & O --> P[Write Notification_Log with LogKey]
    P --> C
```

**Rules**

| Rule | Detail |
|---|---|
| **Band rule** | A threshold is due when `Days` is **at or below** it and it has not been logged. The flow checks the log instead of testing exact equality, so a missed run does not skip a notification. If several thresholds are due at once (for example a new record created at 20 days), it sends **only the lowest** one. Higher thresholds are never sent afterwards, because Days only decreases. |
| **NOTICE rule** | Applies only when `NoticePeriodDays + NoticeBufferDays > 90`, that is, when the notice deadline comes before the 90-day alert can warn of it. Due when `DaysToNotice ≤ NoticeBufferDays` (default 30) and `DaysToNotice ≥ 0`. For other items, the 90-day message states the notice deadline. |
| **Status rules** | At the first alert (NOTICE or 90), set `RenewalStatus` to `Renewal Planning` if it is still `Active`. When `Days < 0` and status is Active, Renewal Planning, or Renewal In Progress, set status to `Expired`. |
| **Write on change** | Update the item only if `ExpiryBand` or `RenewalStatus` changes. Over the life of a record this is about 6–8 updates, not one per day. |
| **Dedup keys** | `{LicenseID}\|NOTICE`, `{LicenseID}\|90` … `{LicenseID}\|7`, `{LicenseID}\|EXPIRED` for the first expired message. |
| **Expired repeat** | After the first expired message, repeat on **Mondays** with key `{LicenseID}\|EXPIRED\|W{Monday date}` until the status changes to Renewed or Will Not Renew. |
| **Auto-renew wording** | When `AutoRenew = Yes`, the subject and body say "Auto-renews on {ExpiryDate}. Act before {NoticeDeadline} to cancel or change." |

**Expression examples**

- Today (Bangkok): `startOfDay(convertFromUtc(utcNow(),'SE Asia Standard Time'))`
- Days to expiry: `div(sub(ticks(item()?['ExpiryDate']), ticks(variables('Today'))), 864000000000)`
- OData filter: `RenewalStatus ne 'Renewed' and RenewalStatus ne 'Will Not Renew'`
- Log check: Get items on `Notification_Log` with `LogKey eq '@{variables('LogKey')}'`, Top Count 1

### 7.2 Flow F2 — Annual Application Review Reminder

| Attribute | Value |
|---|---|
| Trigger | Recurrence — weekly, Monday 09:00 |
| Logic | Applications where `NextReviewDate ≤ Today + 30` and `Lifecycle ≠ Retired` |
| Action | Email Business and Technical Owner a summary of the record with a **"Confirm record"** link (list item edit form). Confirming means updating `LastReviewDate` |
| Escalation | If overdue by more than 30 days, CC the Owning Unit Head and add to the weekly CCoE digest |

### 7.3 Flow F3 — On Review Confirmation

Merged into F4 in v0.2, so that each list has one item-level flow and one trigger guard.

### 7.4 Flow F4 — Record Maintenance (one flow per list)

| Attribute | Value |
|---|---|
| Trigger | When an item is created or modified (Applications, Technology, Licenses, App-Technology Map) |
| Trigger condition | Modifier is not the service account, so the flow does not re-trigger on its own updates |
| Concurrency | **Concurrency control on, degree of parallelism = 1**, so ID assignment cannot hand out the same number twice |
| Change detection | **"Get changes for an item or a file (properties only)"** with the trigger window, to find which columns changed (needs versioning, which is on) |

**Actions**

| # | Action | Lists |
|---|---|---|
| 1 | If the ID is blank, read the counter from `Config`, assign the next ID, and increment the counter | Applications, Technology, Licenses |
| 2 | If `LastReviewDate` changed, set `NextReviewDate = LastReviewDate + 365` | Applications |
| 3 | Recalculate `Completeness` % of mandatory fields. Write it **only if the value changed** | Applications, Technology, Licenses |
| 4 | Build `Title = {AppID}-{TechID}`. If that title already exists, delete the new row and email the creator a link to the existing row. No failure alert is raised for this case | App-Technology Map |
| 5 | Combine all changes into **one** item update, or skip the update if nothing changed | All |

Bulk imports load records with IDs already filled in. After the import, set the `Config` counters to the highest imported number. `AppID`, `TechID`, and `LicenseID` enforce unique values as a safety net.

### 7.5 Flow F5 — Weekly CCoE Digest

Every Monday 09:30, post one Teams message to the CCoE channel with:
- Licenses expiring in 30 / 90 days, and notice deadlines in the next 60 days
- Expired items
- Reviews overdue (with more than 30 days overdue highlighted)
- Records below 80% completeness
- Technology reaching **end of support within 180 days**
- Records with an owner issue

### 7.6 Flow F6 — Monthly Owner Check & End-of-Support Notice

| Attribute | Value |
|---|---|
| Trigger | Recurrence — first Monday of the month, 10:00 |
| Owner check | For each distinct owner in Applications (Business, Technical) and Technology (TechOwner), call **Office 365 Users – Get user profile (V2)**. If the call fails (user not found) or the account is disabled, set `OwnerIssue = Yes` and `OwnerIssueNote` on the affected records. Clear the flag when the owner is valid again. Write only on change |
| Owner notification | Email the Owning Unit Head of each affected application, asking them to reassign within 2 weeks (§12.3) |
| End-of-support notice | Email each `TechOwner` a list of their technology items with `EndOfSupportDate` within the `EoSThresholdsDays` (180 / 90), with the impacted applications |

### 7.7 Flow F7 — Monthly Backup Export

On the first day of each month at 06:00, export every list to CSV (**Create CSV table**) and save the files to the restricted `Registry Backups` library in a dated folder. Keep 12 months of exports.

### 7.8 Notification content template

> **[SCBX App Registry] License expiring in 37 days — LIC-023 SQL Server Enterprise**
>
> | | |
> |---|---|
> | Expiry date | 31 Dec 2026 |
> | Notice deadline | 2 Oct 2026 (90 days' notice) |
> | Auto-renew | No |
> | Renewal owner | *Name* |
> | Vendor | Microsoft |
> | Impacted applications | APP-002, APP-017 (**Critical**), APP-031 |
> | Current status | Renewal Planning |
>
> Action: update **Renewal Status** in the registry once renewal is in progress. *(link to item)*

For auto-renewing items, the subject reads **"Auto-renews in N days — act before {NoticeDeadline} to cancel or change"**.

---

## 8. Security & Access Control

### 8.1 Roles

| Role | Members | Access |
|---|---|---|
| Registry Admin | CCoE (2–3 named people) | Full Control on site |
| Contributors | Application owners, technology owners, renewal owners | **Contribute without delete** on Applications, Technology, Map, Licenses |
| Readers | Management, architects, support team | Read on site + Power BI viewer |
| Procurement / Finance | Named group | Edit on `License_Financials` |
| Service account | `svc-appregistry` | Edit on all lists (flows). Edit on `Notification_Log` and `Registry Backups` |

Use **Entra ID security groups**, not individual users, for all permission assignments: `AppReg-Admins`, `AppReg-Contributors`, `AppReg-Readers`, `AppReg-Finance`.

### 8.2 Controls

- Private SharePoint site. Disable external sharing.
- Apply the SCBX sensitivity label (e.g. *Confidential – Internal*) to the site.
- Enable **versioning** on all lists and keep **500 major versions**. Because automation writes only on change, this covers many years of human edits.
- Record deletion is limited to Registry Admins, through a custom **Contribute without delete** permission level for Contributors. Contributors retire records instead (Lifecycle = Retired).
- `Notification_Log` is written only by the service account and is read-only for Admins.
- Microsoft Purview audit log covers access and changes (tenant-level capability).
- Do **not** store secrets, license keys, or credentials in the registry. Store only a reference to where they are held (e.g. Key Vault / vendor portal).
- The service account is excluded from interactive MFA only as allowed by the SCBX Conditional Access standard (for example, limited to trusted locations), as agreed in O2.

### 8.3 Sensitive fields

SharePoint Lists do not support column-level security, so cost data is kept out of the main Licenses list.

- **Default (Option A):** `AnnualCost` and `ContractDoc` are in the separate `License_Financials` list (§5.6), linked by `LicenseID`. Permission inheritance is broken: only Procurement/Finance and CCoE Admins have access. Power BI shows cost only in a separate page or report shared with the same group.
- **Option B:** keep cost out of the registry and link to the procurement system. If O4 chooses Option B, `License_Financials` is not created.

---

## 9. Reporting (Power BI)

### 9.1 Dataset

| Item | Design |
|---|---|
| Connector | SharePoint Online List (2.0 implementation) |
| Mode | Import |
| Refresh | Daily 09:00 (after F1 completes). Refresh failure emails to Registry Admins |
| Workspace | `CCoE – App Registry` (dedicated workspace with Entra ID group access) |
| Credentials | Service account (OAuth) |
| Licensing | **Pro for the author and every viewer** (A2, O1). Some key persons already have Pro. The author and backup Registry Admin get Pro by request, and other viewers are added on request. The refresh credential (service account) does not need Pro |
| Audience without Pro | Owners and contributors use the Lists views (§6.1) in the Teams tab. CCoE receives the F5 weekly digest. The report is not shared with Power BI Free users, because they cannot open it |

**Model:** `Applications`, `Technology`, and `Licenses`, with `App-Technology Map` and `LicenseAppMap` (from `RelatedApplication`) as bridge tables, and a `Date` table related to `ExpiryDate`. Vendor and Unit names are merged into these tables as columns in Power Query. This avoids an ambiguous Vendor → Technology → Licenses path. Data is read through SharePoint REST, with person columns expanded to name and email and dates converted to the Bangkok calendar date. `License_Financials` is loaded only into the restricted cost report. Details: [`implementation/04-powerbi`](implementation/04-powerbi/README.md).

### 9.2 Key measures (DAX)

The Power BI service evaluates `TODAY()` in **UTC**, which is one day behind Bangkok between 00:00 and 07:00. All date logic uses a Bangkok "today" measure instead.

```DAX
Today BKK =
VAR _Now = UTCNOW() + TIME(7, 0, 0)
RETURN DATE(YEAR(_Now), MONTH(_Now), DAY(_Now))

Active Apps = CALCULATE(COUNTROWS(Applications), Applications[Lifecycle] <> "Retired")

Critical Apps = CALCULATE([Active Apps], Applications[Criticality] = "Critical")

Days To Expiry =
VAR _Today = [Today BKK]
RETURN INT(SELECTEDVALUE(Licenses[ExpiryDate]) - _Today)

Expiring 30d =
VAR _Today = [Today BKK]
RETURN
CALCULATE(
    COUNTROWS(Licenses),
    Licenses[ExpiryDate] >= _Today,
    Licenses[ExpiryDate] <= _Today + 30,
    NOT Licenses[RenewalStatus] IN {"Renewed", "Will Not Renew"}
)

Notice Due 60d =
VAR _Today = [Today BKK]
RETURN
CALCULATE(
    COUNTROWS(Licenses),
    Licenses[NoticeDeadline] >= _Today,
    Licenses[NoticeDeadline] <= _Today + 60,
    NOT Licenses[RenewalStatus] IN {"Renewed", "Will Not Renew"}
)

Expired Items =
VAR _Today = [Today BKK]
RETURN
CALCULATE(
    COUNTROWS(Licenses),
    Licenses[ExpiryDate] < _Today,
    NOT Licenses[RenewalStatus] IN {"Renewed", "Will Not Renew"}
)

Reviews Overdue =
VAR _Today = [Today BKK]
RETURN CALCULATE([Active Apps], Applications[NextReviewDate] < _Today)

Owner Issues = CALCULATE([Active Apps], Applications[OwnerIssue] = TRUE())

Avg Completeness = AVERAGE(Applications[Completeness])
```

### 9.3 Report pages

| Page | Content |
|---|---|
| **1. Portfolio Overview** | KPI cards (active apps, critical, retiring), apps by hosting model, lifecycle, owning unit, criticality |
| **2. License & Expiry** | Expiry band and notice-deadline KPIs, timeline of the next 12 months, table of items with impacted apps, filter by vendor and type |
| **3. Impact Analysis** | Select a license/technology → impacted applications and owners (via bridge table) |
| **4. Governance Health** | Reviews overdue, completeness by owner, critical apps without DR/RTO/RPO, unconfirmed criticality, technology near end of support, **owner issues** (from F6) |
| **5. Application Detail** | Drill-through: one application with all technologies, licenses, owners, and links |

---

## 10. Integration with Jira

The registry is the master list of applications for both Jira instances:

- **SCBX Support JSM**: support tickets reference the application.
- **CSE Jira Software**: CSE work items use the **Application** field (CSE Jira Operating Model §5.2).

O7 confirms which instance(s) carry the field.

| Integration | v1 approach | Later option |
|---|---|---|
| Application reference on tickets | Single-select field (**SCBX App ID** in JSM, **Application** in CSE Jira) with values `AppID – Name`, maintained by the Registry Admin from the registry's App ID view (about 50 values, low change rate) | Scheduled sync via Jira REST API (needs a premium HTTP connector or an Atlassian Automation pull), or JSM Assets (§13.1) |
| Link from ticket to app record | Registry item URL in the field description or a Confluence lookup page | JSM Assets object field |
| Ticket metrics per app | Not in v1 | Power BI joins a Jira export on App ID |
| Lifecycle reminders | **The registry sends all expiry, notice, EoS, and review reminders.** CSE Jira lifecycle Tasks are created only when CSE has real work to do (for example, a renewal CSE coordinates), and reference the App ID or License ID. The CSE Jira Operating Model §14.3 is updated to match (O8) | — |

**Rules:**
- The registry never stores tickets, and Jira never stores application metadata beyond the App ID.
- When an application is added or retired, the Registry Admin updates the Jira field values within the same month (§12.2).

---

## 11. Non-Functional Requirements

| Category | Requirement | How it is met |
|---|---|---|
| Availability | Business hours. Short outage tolerated | Microsoft 365 SaaS SLA |
| Capacity | Fewer than 1,000 items per list | Well below list view thresholds. Index `AppID`, `TechID`, `LicenseID`, `ExpiryDate`, and `Notification_Log.LogKey` |
| Lookup limits | Views must stay below the SharePoint lookup-column threshold (12) | No more than 8 lookup/person columns per view (§6.1). Use the map list instead of many lookup columns |
| Backup / Recovery | Recover from accidental deletion or corruption | Recycle bin + version history + **F7 monthly CSV export** to a restricted library, kept 12 months |
| Auditability | Who changed what, when | List versioning (500 versions, automation writes only on change) + Purview audit + Notification_Log |
| Maintainability | No custom code to patch | Configuration-only. Thresholds and recipients kept in the `Config` list. Admin runbook |
| Portability | Exit to Dataverse, JSM Assets, or iTop | Stable IDs, flat lists, CSV export |
| Time zone | All dates and "today" evaluated in Bangkok time (UTC+7) | Flow time zone and the `Today BKK` measure |
| Language | EN (Thai allowed in free text) | |

---

## 12. Operating Model

### 12.1 RACI

| Activity | CCoE Registry Admin | App Business Owner | App Technical Owner | License / Renewal Owner | Procurement | M365 Admin |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| Register new application | A | C | R | | | |
| Maintain application record | C | A | R | | | |
| Annual review confirmation | I | A | R | | | |
| Confirm criticality against BIA | A | R | C | | | |
| Maintain technology record | A/R | | C | | | |
| Maintain license/contract record | C | | | A/R | C | |
| Maintain cost data (`License_Financials`) | I | | | C | A/R | |
| Act on expiry or notice notification | I | I | C | A/R | R | |
| Reassign owner after owner-issue flag | A | R | | | | |
| Retire application | A | R | R | | | |
| Update Jira App ID field values | A/R | | | | | |
| Flow and report maintenance | A/R | | | | | C |
| Access management | A/R | | | | | C |
| Quarterly data quality review | A/R | I | I | I | | |

### 12.2 Governance cadence

| Cadence | Activity |
|---|---|
| Daily | F1 expiry and notice evaluation (automated) |
| Weekly | F2 review reminders and F5 CCoE digest (automated). Review of open renewals |
| Monthly | F6 owner check and EoS notice, F7 backup (automated). Check flow run history. Update Jira App ID values |
| Quarterly | Data quality review (completeness below 80%, owner issues, unconfirmed criticality, stale records) |
| Annually | Full application review by owners. Review the design and decide whether to stay on Lists or move to Dataverse / JSM Assets / iTop |

### 12.3 Joiner / Mover / Leaver

- F6 flags owners who are disabled or not found in Entra ID each month (§7.6). The flags appear in the "Owner Issue" view, the weekly digest, and Power BI.
- The Unit Head reassigns ownership within 2 weeks. F6 clears the flag on its next run.

---

## 13. Future Roadmap and Exit Criteria

| Trigger | Next step |
|---|---|
| Items grow beyond ~2,000 per list, or relationships become complex (multi-level dependencies) | Migrate to **Dataverse + model-driven Power App** (premium licensing) or **JSM Assets** |
| Need for CMDB capabilities (topology, impact graphs, discovery, CI lifecycle) | Re-evaluate **JSM Assets** or **iTop** (self-hosted or SaaS) |
| Need for automated cloud inventory | Pull from Azure Resource Graph / AWS Config / GCP Asset Inventory into Power BI or Dataverse |
| Application owners find Lists forms hard to use | Add a **Canvas Power App** or Power Apps list form over the existing Lists (no data migration) |

### 13.1 Alternative considered: JSM Assets (not selected)

**Decision (O9, 29 Nov 2026): Microsoft 365.** All users already work in M365, so owners need no new tool, account, or training to maintain their records. Lists, Power Automate, and Power BI are confirmed in the SCBX subscription. CCoE also owns the M365 site directly, while the JSM site is administered by the SCBX Support team.

The comparison below is kept for reference. JSM Assets stays an exit option (§13) if CMDB needs grow.

SCBX has 2 JSM licenses available. Assets is included in JSM / Service Collection **Standard** and above, priced by object count (Standard includes 5,000 objects; this registry needs about 1,200–1,400).

| | M365 (this design) | JSM Assets |
|---|---|---|
| Fit for data model | Good, with a separate map list | Good. Native references and dependency graph |
| Ticket linking | Manual select-list field | Native Assets field on JSM and Jira tickets (same site) |
| Expiry automation | Power Automate | Jira automation (scheduled rule with an object search). Site quota is shared with the Support team |
| Reporting | Power BI (strong) | Basic Assets reports. Power BI via API optional |
| Extra licensing | Power BI Pro for viewers (unless E5) and 1 M365 license for the service account | About $0 if the 2 seats are on Standard/Premium and unused. Owners edit with the Assets User role (to be confirmed) or through portal requests |
| Administration | CCoE owns the site | Site administered by the SCBX Support team |
| User familiarity | All staff already use M365 | Owners would need Atlassian accounts and Assets access |

If the registry later moves to JSM Assets, §5 (data model), the §7.1 and §7.8 rules, §8.1 roles, and §12 (operating model) carry over unchanged.

---

## 14. Implementation Plan (about 5–6 weeks elapsed)

The detailed breakdown is in [`app_registry_implementation_breakdown_v0.2.md`](app_registry_implementation_breakdown_v0.2.md).

| Phase | Weeks | Activities | Exit gate |
|---|---|---|---|
| **P0 — Prepare** | W0 | Close O3, O4, O8. Request the service account (O2) and Power BI Pro licenses. Send the data collection template | G0: decisions recorded, service account and Pro licenses requested |
| **P1 — Foundation** | W1 | Site, groups, lists, views, forms, Config | G1: lists reviewed by CCoE |
| **P2 — Data** | W1–W3 | Clean, assign IDs, import, validate | G2: 50 apps loaded, average completeness ≥ 80% |
| **P3 — Automate** | W2–W3 | F1, F2, F4–F7 in test mode | G3: flow tests pass, notifications to CCoE only |
| **P4 — Report** | W3–W4 | Power BI dataset and 5 pages | G4: counts match lists (T9) |
| **P5 — Validate & go live** | W4–W5 | UAT, security review, `NotifyMode = Live` | G5: UAT and security sign-off |
| **P6 — Hypercare** | W5–W6 | Monitor runs, fix defects, runbook, handover | G6: 2 weeks with no unexplained failed runs |

The service account (O2) is on the critical path. Flows can be built under a Registry Admin account inside the solution and re-pointed to the service account through connection references when it is ready.

### 14.1 Test cases

| # | Test | Expected result |
|---|---|---|
| T1 | License expiring in 89 days | 90-day notification sent once and logged. Status → Renewal Planning |
| T2 | Flow does not run for 2 days across the 60-day threshold | Notification still sent on the next run (band logic) |
| T3 | License with 3 mapped applications, 1 Critical | Message lists all 3 and flags the Critical one |
| T4 | Status set to Renewed | No further notifications |
| T5 | Expired item | First expired notification, then weekly on Mondays until the status changes |
| T6 | Owner confirms review (updates `LastReviewDate`) | NextReviewDate = +365 days |
| T7 | Reader account attempts edit | Denied |
| T8 | Restore a deleted item from the recycle bin | Item and version history restored |
| T9 | Power BI refresh, checked at 06:30 Bangkok time | Matches list counts. Days to expiry is correct in UTC+7 |
| T10 | License with `NoticePeriodDays = 120`, expiry in 150 days | NOTICE alert sent once (30 days before the notice deadline) |
| T11 | F1 runs for 10 consecutive days on a license that stays in the same band | No new versions after the first band update |
| T12 | Expired license, status unchanged, over 3 Mondays | 3 weekly notifications with different week keys; status = Expired |
| T13 | License with `AutoRenew = Yes`, 60 days to expiry | Message uses the auto-renew wording |
| T14 | Application review overdue by 31 days | Unit Head CC'd; app listed in the digest |
| T15 | 10 applications created within 1 minute | 10 distinct, sequential `APP-###` IDs |
| T16 | Owner edits only `LastReviewDate` | `NextReviewDate` = +365; one extra version only |
| T17 | Duplicate App–Technology map row created | Row removed; creator notified; no failure alert |
| T18 | Technical Owner account disabled in Entra (test user) | F6 sets `OwnerIssue`; Unit Head notified; Power BI shows it |
| T19 | New license created 20 days before expiry | Only the 30-day notification is sent; 90/60 are never sent |
| T20 | Contributor attempts to delete an application | Denied; can set Lifecycle = Retired |

---

## 15. Risks & Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Data becomes stale | Registry loses trust | Annual review flow, completeness KPI, quarterly CCoE review |
| Flow owner leaves | Notifications stop | Service account ownership plus a co-owner. Failure alerts |
| Owners leave without handover | Records have no accountable owner | F6 monthly owner check; Unit Head reassigns within 2 weeks |
| Notification fatigue | Owners ignore emails | Fixed thresholds only, deduplicated via log, one reminder source (principle 2), weekly digest instead of daily |
| Notice deadline missed on long-notice contracts | Forced renewal or lost negotiation leverage | NOTICE alert based on `NoticePeriodDays` (§7.1) |
| Version history lost to automation updates | Audit trail incomplete | Write-on-change rule; 500 versions |
| Cost or contract data exposed | Confidentiality breach | Separate restricted `License_Financials` list. Sensitivity label |
| Scope creep toward a full CMDB | Lists become unmanageable | Exit criteria in §13. Change control through CCoE |
| Report viewers without Power BI Pro | Management cannot open the report | Viewer list agreed before sharing; Pro requested for viewers who need it (O1); Lists views and digest for everyone else |

---

## 16. Open Items / Decisions Required

| # | Item | Owner | Due |
|---|---|---|---|
| O1 | **Closed (29 Nov 2026):** Lists, Power Automate, and Power BI are in the SCBX subscription. Some key persons already have Power BI Pro. Pro licenses are requested for the report author and backup Registry Admin, and for any agreed viewer who does not have one. Staff without Pro use the Lists views and the weekly digest (§9.1) | M365 Admin / CCoE Lead | Closed |
| O2 | Provision service account `svc-appregistry`: licensed mailbox, Teams license and membership of the alerts team, Conditional Access / MFA approach per SCBX standard | IAM | End W1 |
| O3 | Confirm data classification of the registry and the sensitivity label | Security | End W0 |
| O4 | Confirm cost data approach: Option A (`License_Financials`, default) or Option B (§8.3) | CCoE Lead / Procurement | End W0 |
| O5 | Confirm the source and owner of the initial license data | Procurement | End W1 |
| O6 | Agree on criticality definitions (align with SCBX BIA / IT risk standard) | CCoE / Risk | End W2 |
| O7 | Confirm which Jira instance(s) carry the App ID field: SCBX Support JSM, CSE Jira Software, or both | Support Lead / CSE Team Lead | End W2 |
| O8 | Confirm the registry is the CSE application register and the only source of expiry reminders; update CSE Jira Operating Model §5.2 and §14.3 | CSE Team Lead | End W0 |
| O9 | ~~Platform decision: M365 or JSM Assets~~ **Closed 29 Nov 2026: Microsoft 365** (§13.1) | CCoE Lead | Closed |
| O10 | ~~Build route~~ **Closed 1 Dec 2026: no PowerShell.** Lists are created by the F0 setup flow (SharePoint REST through the standard "Send an HTTP request to SharePoint" action, run as a site owner) and data is loaded by the F8 Excel import flow. Both are built in a test tenant and moved as flow packages. No app registration or admin consent is needed | CCoE Lead | Closed |

---

## Appendix A — Initial Data Collection Template (Excel)

Collect data in this format, then import it into Lists.

The template is [`implementation/02-data/AppRegistry_Data_Collection_Template.xlsx`](implementation/02-data/AppRegistry_Data_Collection_Template.xlsx). It has drop-downs and a field dictionary, and loads with `Import-AppRegistryData.ps1`.

**Sheet `Units`:** `UnitName | UnitHeadEmail`

**Sheet `Vendors`:** `VendorName | AccountManager | SupportContact | Remarks`

**Sheet `Applications`:** `AppID | ApplicationName | Description | BusinessOwnerEmail | TechnicalOwnerEmail | SupportGroup | OwningUnit | Criticality | Lifecycle | HostingModel | CloudAccountRef | DataClassification | InternetFacing | RTO | RPO | DRAvailable | ConsumingEntities | RepoURL | DocURL | GoLiveDate | RetirementDate | LastReviewDate | Remarks`

**Sheet `Technology`:** `TechID | ProductName | Vendor | TechType | Version | EndOfSupportDate | TechOwnerEmail | Standard | Remarks`

**Sheet `Licenses`:** `LicenseID | Title | ItemType | TechID | RelatedAppIDs | Vendor | LicenseModel | Quantity | StartDate | ExpiryDate | NoticePeriodDays | AutoRenew | ContractRef | LicenseOwnerEmail | RenewalOwnerEmail | RenewalStatus | Remarks`

**Sheet `AppTechMap`:** `AppID | TechID | Environment | UsageNote`

**Sheet `LicenseFinancials`** (collected from Procurement only, stored separately): `LicenseID | AnnualCostTHB | ContractDocLink | Remarks`

Use data validation drop-downs matching the list choice values. Dates use the `yyyy-mm-dd` format. Pre-fill the Applications sheet from the existing SCBX Port application list so that owners only confirm and complete it.

## Appendix B — Choice Values Master

| Field | Values |
|---|---|
| Criticality | Critical, High, Medium, Low |
| Lifecycle | Planned, In Development, Production, Retiring, Retired |
| HostingModel | Azure, AWS, GCP, On-Premises, SaaS, Hybrid |
| ItemType | Software License, SaaS Subscription, Support & Maintenance, SSL-TLS Certificate, Domain, Hardware Warranty, Cloud Commitment, Other |
| RenewalStatus | Active, Renewal Planning, Renewal In Progress, Renewed, Will Not Renew, Expired |
| ExpiryBand | Healthy, ≤90, ≤60, ≤30, ≤7, Expired |
| Standard | Approved, Tolerated, Deprecated, Prohibited |
| Notification Threshold | NOTICE, 90, 60, 30, 7, EXPIRED, REVIEW, EOS-180, EOS-90 |

## Appendix C — Changes from v0.1

The review findings (R1–R20) and how each was resolved are listed in the [implementation breakdown v0.2 §2](app_registry_implementation_breakdown_v0.2.md#2-design-review-findings-and-resolution).

| Ref | Change | Section |
|---|---|---|
| R1 | Removed stored `DaysToExpiry`. `ExpiryBand` and status written only on change. Versioning raised to 500. Principle 6 "write only on change" | §2.3, §5.4, §7.1, §8.2, §11 |
| R2 | Added `NoticeDeadline` calculated column, `NoticeBufferDays` config, and NOTICE alert | §5.4, §5.6, §6.1, §7.1, §7.8 |
| R3 | Registry is the CSE application register and only reminder source; Jira lifecycle Tasks only for CSE work. Added O8 | §1, §2.2, §2.3, §10, §16 |
| R4 | F4 concurrency = 1, unique values enforced on IDs, counters set after import | §5.2–5.4, §7.4 |
| R5 | `AnnualCost` and `ContractDoc` moved to restricted `License_Financials` (Option A default) | §5.4, §5.6, §8.1, §8.3, App. A |
| R6 | F3 merged into F4; change detection with "Get changes for an item" | §7.3, §7.4 |
| R7 | `Completeness` written only when changed; one combined update per run | §7.4 |
| R8 | F1 sets `RenewalStatus = Expired`; Expired view uses `ExpiryDate` | §6.1, §7.1 |
| R9 | `LogKey` with weekly key for expired repeats | §5.6, §5.7, §7.1 |
| R10 | End-of-support in weekly digest and monthly TechOwner notice | §7.5, §7.6 |
| R11 | F6 monthly owner check; `OwnerIssue` columns, view, and measure | §5.2, §5.3, §6.1, §7.6, §9, §12.3 |
| R12 | Map `Title` not required, set by F4, duplicate handling | §5.5, §7.4 |
| R13 | `Today BKK` measure used by all DAX date logic | §9.2 |
| R14 | Service account needs Teams license and team membership; posts as Flow bot | §3 C2, §7, §16 O2 |
| R15 | Auto-renew wording in notifications | §7.1, §7.8 |
| R16 | Lookup-per-view rule (max 8) | §6.1, §11 |
| R17 | Jira integration covers both SCBX Support JSM and CSE Jira; O7 reworded | §10, §16 |
| R18 | Power BI viewer licensing made explicit | §3 A2, §9.1, §16 O1 |
| R19 | Plan revised to 5–6 weeks with W0 prerequisites and gates | §14 |
| R20 | `CriticalityConfirmed` column and view; assumption A6 | §3, §5.2, §6.1 |
| — | Added F7 backup flow, missed-threshold rule (T19), delete test (T20), JSM Assets comparison (§13.1) | §7.7, §7.1, §13.1, §14.1, §16 |
| — | **1 Dec 2026 update:** O10 closed (no-PowerShell build route: F0 setup flow, F8 import flow, flows moved as packages with site-address Composes) | §16, `implementation/` |
| — | **29 Nov 2026 build update:** map key not enforced as unique (set by F4); Config columns and counter keys renamed; weekly expired key uses the Monday date; Power BI model merges Vendor/Unit names; Appendix A matches the template | §5.5, §5.6, §5.7, §7.1, §9.1, App. A |
| — | **29 Nov 2026 update:** O9 closed (Microsoft 365). O1 closed: Pro for the author, backup admin, and agreed viewers; Lists views and digest for others | Header, §9.1, §13.1, §14, §15, §16 |
