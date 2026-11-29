# 04 — Power BI: SCBX App & Tech Portfolio

Design v0.2 §9 · Breakdown AR-50 to AR-54 · Test T9

| File | Content |
|---|---|
| `PowerQuery/*.pq` | One file per query: paste into Blank Query → Advanced Editor |
| `Measures.dax` | Date table and all measures |
| `Report-Layout.md` | The 5 report pages, visual by visual |

You need **Power BI Desktop** (free) to build the report. You need **Power BI Pro** to publish and share it (AR-05).

## 1. Build the dataset (AR-50, AR-51)

1. Power BI Desktop → *Home → Transform data → Manage parameters → New*. Create the `SiteUrl` and `SiteRelUrl` parameters (Text), as described in `00_Parameters.pq`.
2. Create the queries (*New source → Blank query → Advanced editor*). Paste each file and name the query **exactly** as the file name, without `.pq`. Create them in this order:
   `fnSPItems`, `fnBkkDate`, `Units`, `Vendors`, `Applications`, `Technology`, `Licenses`, `AppTechMap`, `LicenseAppMap`
3. When prompted for credentials: **Organizational account**, sign in, and set the level to the site URL. *File → Options → Current file → Privacy*: set the source to **Organizational**.
4. Untick *Enable load* on `fnSPItems`, `fnBkkDate`, `Units`, and `Vendors`. Their columns are already merged into Applications, Technology, and Licenses.
5. *Close & apply*.

The queries use SharePoint REST (`Web.Contents` + `RelativePath`) instead of the SharePoint list connector. This gives exact control of person, lookup, and date columns, and keeps scheduled refresh working. Dates are converted to the Bangkok calendar date by `fnBkkDate`, so 31 Dec stays 31 Dec.

## 2. Model (AR-51)

Vendors and Units are merged into the fact tables as columns (Vendor, OwningUnit, UnitHead). This avoids an ambiguous Vendor → Technology → Licenses path. The design's star schema keeps the same fields but has fewer tables.

| From (one side) | To (many side) | Cross-filter | Purpose |
|---|---|---|---|
| `Applications[ID]` | `AppTechMap[ApplicationId]` | **Both** | Technology → apps through the bridge |
| `Technology[ID]` | `AppTechMap[TechnologyId]` | **Both** | App → technologies → licenses (page 5). There's no second path between Applications and Technology, so there's no ambiguity |
| `Technology[ID]` | `Licenses[TechnologyId]` | Single | |
| `Licenses[ID]` | `LicenseAppMap[LicenseItemId]` | Single | Application-specific contracts |
| `Applications[ID]` | `LicenseAppMap[ApplicationId]` | Single | |
| `Date[Date]` | `Licenses[ExpiryDate]` | Single | Expiry timeline |

Then:

- Add the **Date** calculated table and the measures from `Measures.dax` to a `_Measures` table.
- Mark `Date` as a date table.
- Sort `Applications[Criticality]` by `CriticalitySort`.
- Set the URL columns (`ItemUrl`, `RepoURL`, `DocURL`) to *Data category = Web URL*.
- Hide `ID`, `*Id`, and `CriticalitySort` columns from report view.

## 3. Publish and refresh (AR-54)

1. Publish to the workspace **`CCoE – App Registry`**. Give access by Entra group: Admins = Member, Readers = Viewer. Every viewer needs **Pro**.
2. Semantic model → *Settings → Data source credentials*: OAuth2, signed in as the **service account**. That account needs read access to the site, and it doesn't need Pro.
3. *Scheduled refresh*: daily **09:00**, time zone *(UTC+07:00) Bangkok*. Add Registry Admins to the failure notifications.
4. Add the report as a tab in the CCoE Teams channel.

## 4. Cost report (restricted, only if O4 = Option A)

Build a separate small report, **`App Registry – Cost`**, with `Licenses` + `LicenseFinancials.pq`, related on `LicenseID`. Publish it to a separate workspace (or app audience) shared only with AppReg-Finance and AppReg-Admins. The refresh account must be able to read `License_Financials`. Grant the service account Read on it, which the provisioning script already does. Don't add `LicenseFinancials` to the main report.

## 5. Checks (T9)

| Check | Compare with |
|---|---|
| `Active Apps` | Applications view *All Active* item count |
| `Expiring 90d` | Licenses view *Expiring within 90 days* (excluding already-expired items) |
| `Expired Items` | Licenses view *Expired* |
| `Reviews Overdue` | Applications view *Review Overdue* |
| `Days To Expiry` for LIC-901 at **06:30 Bangkok time** | Should equal the value at 09:00. This is the UTC trap that `Today BKK` avoids |
| Impact page: select LIC-903 | APP-901, APP-902, APP-903 |
| Impact page: select LIC-905 | APP-901 (direct RelatedApplication link) |
