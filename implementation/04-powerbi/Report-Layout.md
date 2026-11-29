# Report layout — SCBX App & Tech Portfolio

Five pages (design v0.2 §9.3). The canvas is 16:9. Each page has the title top-left and slicers in the top band. Measures are in `_Measures`.

Colours: use one accent colour for counts. Use red, amber, and green only for status (Expired / ≤30 / Healthy, Critical / High / Low), so the colour always means status.

---

## Page 1 — Portfolio Overview

| Area | Visual | Fields |
|---|---|---|
| Slicers | Slicer ×3 (dropdown) | `Applications[OwningUnit]`, `Applications[HostingModel]`, `Applications[Lifecycle]` (default: all except Retired) |
| KPI row | Card ×4 | `Active Apps`, `Critical Apps`, `Retiring Apps`, `Avg Completeness` (format 0"%") |
| Left | Clustered bar | Axis `Applications[HostingModel]` · Value `Active Apps` |
| Middle | Clustered bar | Axis `Applications[OwningUnit]` · Value `Active Apps` · sorted descending |
| Right | Stacked column | Axis `Applications[Lifecycle]` · Legend `Applications[Criticality]` · Value `Active Apps` |
| Bottom | Table | `AppID`, `Title`, `Criticality`, `Lifecycle`, `HostingModel`, `OwningUnit`, `BusinessOwner`, `TechnicalOwner`, `Completeness` · drill-through to page 5 |

## Page 2 — License & Expiry

| Area | Visual | Fields |
|---|---|---|
| Slicers | Slicer ×3 | `Licenses[Vendor]`, `Licenses[ItemType]`, `Licenses[RenewalStatus]` (default: open statuses) |
| KPI row | Card ×4 | `Expired Items`, `Expiring 30d`, `Expiring 90d`, `Notice Due 60d` |
| Timeline | Clustered column | Axis `Date[Month]` (filter: next 12 months, relative date filter on `Date[Date]`) · Value `Open Licenses` · Legend `Licenses[ItemType]` |
| Table | Table | `LicenseID`, `Title`, `ItemType`, `Vendor`, `ExpiryDate`, `NoticeDeadline`, `Days To Expiry`, `Expiry Band (live)`, `RenewalOwner`, `RenewalStatus`, `AutoRenew`, `ItemUrl` (as link). Visual filter: `Licenses[IsOpen] = True`. Sort by `ExpiryDate` ascending. Conditional background on `Expiry Band (live)`: Expired red, ≤7 and ≤30 amber, ≤60 and ≤90 yellow |

## Page 3 — Impact Analysis

| Area | Visual | Fields |
|---|---|---|
| Left | Slicer (list, search on, single select) | `Licenses[LicenseLabel]` |
| Left | Slicer (list, search on) | `Technology[TechLabel]` (use either slicer, not both) |
| Top | Card ×2 | `Impacted App Count`, `Impacted Critical Apps` |
| Main | Table | `Applications[AppID]`, `Title`, `Criticality`, `TechnicalOwner`, `BusinessOwner`, `OwningUnit`, `ItemUrl` · **Visual filter: `Is Impacted` is 1** |
| Right | Table | `Licenses[LicenseID]`, `Title`, `ExpiryDate`, `RenewalStatus` for the selected technology (filters through Technology → Licenses) |

Tip: add a *Clear selection* button (Bookmark that resets both slicers).

## Page 4 — Governance Health

| Area | Visual | Fields |
|---|---|---|
| KPI row | Card ×6 | `Reviews Overdue`, `Apps Below 80%`, `Critical Without DR or RTO`, `Criticality Unconfirmed`, `Owner Issues`, `Tech EoS 12m` |
| Left | Table: *Reviews overdue* | `AppID`, `Title`, `NextReviewDate`, `BusinessOwner`, `OwningUnit` · filter `NextReviewDate` < today (relative date: "is before today") |
| Middle | Bar: *Completeness by owner* | Axis `Applications[TechnicalOwner]` · Value `Avg Completeness` · sorted ascending · constant line at 80 |
| Right | Table: *Critical without DR/RTO/RPO* | `AppID`, `Title`, `DRAvailable`, `RTO`, `RPO` · filter `Criticality = Critical` and visual filter on (`DRAvailable` ≠ Yes or RTO blank or RPO blank) |
| Bottom-left | Table: *Owner issues* | `AppID`, `Title`, `OwnerIssueNote`, `UnitHead` · filter `OwnerIssue = True` |
| Bottom-right | Table: *End of support ≤ 12 months* | `Technology[TechID]`, `Title`, `Version`, `EndOfSupportDate`, `TechOwner` · filter relative date "in the next 12 months" or before today |

## Page 5 — Application Detail (drill-through)

| Area | Visual | Fields |
|---|---|---|
| Drill-through field | — | `Applications[AppID]` (keep all filters off) |
| Header | Multi-row card | `AppID`, `Title`, `Criticality`, `Lifecycle`, `HostingModel`, `CloudAccountRef`, `DataClassification`, `InternetFacing` |
| Owners | Multi-row card | `BusinessOwner`, `TechnicalOwner`, `OwningUnit`, `UnitHead`, `SupportGroup` |
| Resilience | Multi-row card | `RTO`, `RPO`, `DRAvailable`, `LastReviewDate`, `NextReviewDate`, `Completeness` |
| Technologies | Table | `Technology[TechID]`, `Title`, `Version`, `EndOfSupportDate`, `AppTechMap[Environment]`, `AppTechMap[UsageNote]` |
| Licenses | Table | `Licenses[LicenseID]`, `Title`, `ExpiryDate`, `RenewalStatus`, `RenewalOwner` (through Technology; add `LicenseAppMap` for direct contracts) |
| Links | Table | `ItemUrl`, `RepoURL`, `DocURL` (Web URL, shown as icons) |

On page 5, the Technologies and Licenses tables are filtered by the drill-through app through Applications → AppTechMap → Technology → Licenses. Both bridge relationships are set to Both (README §2).

That path doesn't include **application-specific contracts** (`RelatedApplication`). Show them in a second small table, **Application-specific contracts**. First add these calculated columns to `LicenseAppMap` (*Modeling → New column*):

```DAX
Contract = RELATED ( Licenses[LicenseLabel] )
Contract Expiry = RELATED ( Licenses[ExpiryDate] )
Contract Status = RELATED ( Licenses[RenewalStatus] )
```

The table uses `LicenseAppMap[Contract]`, `[Contract Expiry]`, and `[Contract Status]`. The drill-through app filters it through `Applications → LicenseAppMap`.
