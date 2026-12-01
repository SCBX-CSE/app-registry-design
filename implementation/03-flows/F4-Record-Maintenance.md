# F4 — Record Maintenance (one flow per list)

Design v0.2 §7.3–§7.4 · Breakdown AR-44 · Tests T6, T15, T16, T17

Build **four flows** with the same skeleton:

| Flow | List | Does |
|---|---|---|
| `F4a Applications` | Applications | ID, Next Review Date, Completeness |
| `F4b Technology` | Technology | ID, Completeness |
| `F4c Licenses` | Licenses & Contracts | ID, Completeness |
| `F4d Map` | App-Technology Map | Map key, duplicate removal |

> Switch F4 on **after** the initial data import. The import script already sets IDs, Completeness, and Next Review Date.

## Trigger and settings (all four)

| Setting | Value |
|---|---|
| Trigger | SharePoint · **When an item is created or modified**, Site `SiteUrl`, List (per flow) |
| Trigger condition (Settings → Trigger conditions) | `@not(equals(toLower(triggerOutputs()?['body/Editor/Email']), 'svc-appregistry@scbx.com'))` |
| Concurrency control (Settings) | **On, Degree of parallelism = 1** (R4: IDs are never handed out twice) |

After a package import, **re-select the site and list in the trigger**: triggers can't use the `SiteUrl` Compose. Write the email of the **connection account** in the trigger condition, in lower case. While you build the flows under your own account, put your own email there. Change it to the service account when you switch the connection references. Otherwise the flow triggers on its own updates.

## Variables (top level, before `Scope Try`)

| Variable | Type | Initial value |
|---|---|---|
| `Patch` | Object | `{}` |

To add a column to the patch, use these two actions. A variable can't refer to itself in Set variable, so the Compose is needed.

```
Compose  tmp_<Column>     setProperty(variables('Patch'), '<Column>', <value>)
Set variable  Patch  =    outputs('tmp_<Column>')
```

## Common helper: "has value"

For any column, `not(empty(string(coalesce(<value>, ''))))`. It works for text, numbers (0 counts as filled), choices, lookups, and people.

Trigger values: `triggerOutputs()?['body/<InternalName>']`. Choice columns use `/Value`, lookups `/Id`, and people `/Claims`. Below, `T('<x>')` is short for `triggerOutputs()?['body/<x>']`.

---

## F4a Applications

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | Config | — | Common §3 |
| 2 | `Get changes` | SharePoint · Get changes for an item or a file (properties only) | Site `SiteUrl` · List `Applications` · Id `T('ID')` · Since `triggerOutputs()?['body/{TriggerWindowStartToken}']` · Include minor versions No |
| 3 | `Need ID?` | Condition | `empty(coalesce(T('AppID'), ''))` is `true` |
| 3.1 | *(Yes)* `Get counter` | Get items | List `Config` · Filter `Title eq 'LastAppNo'` · Top 1 |
| 3.2 | *(Yes)* `NextNo` | Compose | `add(int(first(body('Get_counter')?['value'])?['ConfigValue']), 1)` |
| 3.3 | *(Yes)* `MERGE counter` | HTTP to SharePoint | Common §5, Config item `first(body('Get_counter')?['value'])?['ID']`, body `{"__metadata":{"type":"SP.Data.ConfigListItem"},"ConfigValue":"@{outputs('NextNo')}"}` |
| 3.4 | *(Yes)* `tmp_AppID` → Set `Patch` | Compose, Set variable | `setProperty(variables('Patch'), 'AppID', concat('APP-', formatNumber(outputs('NextNo'), '000')))` |
| 4 | `Review changed?` | Condition | `and(not(empty(coalesce(T('LastReviewDate'), ''))), or(equals(body('Get_changes')?['ColumnHasChanged']?['LastReviewDate'], true), empty(coalesce(T('NextReviewDate'), ''))))` is `true` |
| 4.1 | *(Yes)* `NextReview_local` | Compose | `formatDateTime(addDays(convertFromUtc(T('LastReviewDate'), 'SE Asia Standard Time'), 365), 'yyyy-MM-dd')` |
| 4.2 | *(Yes)* `CurrentNext_local` | Compose | `if(empty(coalesce(T('NextReviewDate'), '')), '', formatDateTime(convertFromUtc(T('NextReviewDate'), 'SE Asia Standard Time'), 'yyyy-MM-dd'))` |
| 4.3 | *(Yes)* `Differs?` | Condition | `not(equals(outputs('NextReview_local'), outputs('CurrentNext_local')))` is `true` |
| 4.4 | *(Yes)* `tmp_Next` → Set `Patch` | Compose, Set variable | `setProperty(variables('Patch'), 'NextReviewDate', concat(outputs('NextReview_local'), 'T12:00:00Z'))` |
| 5 | `Checks` | Compose | array below (15 checks) |
| 6 | `Filter true` | Filter array | From `outputs('Checks')` · `@equals(item(), true)` |
| 7 | `Pct` | Compose | `div(add(mul(length(body('Filter_true')), 100), div(length(outputs('Checks')), 2)), length(outputs('Checks')))` |
| 8 | `Pct changed?` | Condition | `not(equals(float(outputs('Pct')), float(coalesce(T('Completeness'), -1))))` is `true` (SharePoint returns numbers as decimals, for example `85.0`) |
| 8.1 | *(Yes)* `tmp_Pct` → Set `Patch` | Compose, Set variable | `setProperty(variables('Patch'), 'Completeness', outputs('Pct'))` |
| 9 | `Anything to write?` | Condition | `empty(variables('Patch'))` is `false` |
| 9.1 | *(Yes)* `MERGE item` | HTTP to SharePoint | Common §5, Uri `.../Lists/Applications')/items(@{T('ID')})`, Body `setProperty(variables('Patch'), '__metadata', json('{"type":"SP.Data.ApplicationsListItem"}'))` |

Step 5, `Checks`. The same rules are used in `Import-AppRegistryData.ps1`:

```
createArray(
  or(not(empty(coalesce(T('AppID'), ''))), not(empty(string(coalesce(variables('Patch')?['AppID'], ''))))),
  not(empty(string(coalesce(T('Title'), '')))),
  not(empty(string(coalesce(T('Description'), '')))),
  not(empty(string(coalesce(T('BusinessOwner/Claims'), '')))),
  not(empty(string(coalesce(T('TechnicalOwner/Claims'), '')))),
  not(empty(string(coalesce(T('SupportGroup/Value'), '')))),
  not(empty(string(coalesce(T('OwningUnit/Id'), '')))),
  not(empty(string(coalesce(T('Criticality/Value'), '')))),
  not(empty(string(coalesce(T('Lifecycle/Value'), '')))),
  not(empty(string(coalesce(T('HostingModel/Value'), '')))),
  not(empty(string(coalesce(T('DataClassification/Value'), '')))),
  not(empty(string(coalesce(T('LastReviewDate'), '')))),
  or(not(contains(createArray('Critical', 'High'), coalesce(T('Criticality/Value'), ''))), not(empty(string(coalesce(T('RTO'), ''))))),
  or(not(contains(createArray('Critical', 'High'), coalesce(T('Criticality/Value'), ''))), not(empty(string(coalesce(T('RPO'), ''))))),
  or(not(equals(T('Lifecycle/Value'), 'Retiring')), not(empty(string(coalesce(T('RetirementDate'), '')))))
)
```

In the designer, write each `T('X/Y')` as `triggerOutputs()?['body/X/Y']`.

---

## F4b Technology

Same as F4a without step 4:

- Counter key `LastTechNo`, prefix `TEC-`, column `TechID`, entity `SP.Data.TechnologyListItem`.
- `Checks` (5):

```
createArray(
  or(not(empty(coalesce(T('TechID'), ''))), not(empty(string(coalesce(variables('Patch')?['TechID'], ''))))),
  not(empty(string(coalesce(T('Title'), '')))),
  not(empty(string(coalesce(T('Vendor/Id'), '')))),
  not(empty(string(coalesce(T('TechType/Value'), '')))),
  not(empty(string(coalesce(T('TechOwner/Claims'), ''))))
)
```

## F4c Licenses

Same as F4b:

- Counter key `LastLicenseNo`, prefix `LIC-`, column `LicenseID`, entity `SP.Data.LicensesListItem`.
- `Checks` (11):

```
createArray(
  or(not(empty(coalesce(T('LicenseID'), ''))), not(empty(string(coalesce(variables('Patch')?['LicenseID'], ''))))),
  not(empty(string(coalesce(T('Title'), '')))),
  not(empty(string(coalesce(T('ItemType/Value'), '')))),
  or(contains(createArray('Domain', 'Cloud Commitment'), coalesce(T('ItemType/Value'), '')), not(empty(string(coalesce(T('Technology/Id'), ''))))),
  not(empty(string(coalesce(T('Vendor/Id'), '')))),
  not(empty(string(coalesce(T('StartDate'), '')))),
  not(empty(string(coalesce(T('ExpiryDate'), '')))),
  not(empty(string(coalesce(T('NoticePeriodDays'), '')))),
  not(empty(string(coalesce(T('LicenseOwner/Claims'), '')))),
  not(empty(string(coalesce(T('RenewalOwner/Claims'), '')))),
  not(empty(string(coalesce(T('RenewalStatus/Value'), ''))))
)
```

Don't add `ExpiryBand` logic here. F1 owns it.

---

## F4d Map (map key and duplicates)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | `AppKey` | Compose | `coalesce(T('Application/Value'), '')`, the lookup shows the AppID |
| 2 | `TechKey` | Compose | `coalesce(T('Technology/Value'), '')` |
| 3 | `IDs ready?` | Condition | `or(empty(outputs('AppKey')), empty(outputs('TechKey')))` is `true` → **Terminate** (Succeeded). This happens if the app or technology doesn't have its ID yet. Re-save the row later |
| 4 | `Key` | Compose | `concat(outputs('AppKey'), '-', outputs('TechKey'))` |
| 5 | `Same?` | Condition | `equals(outputs('Key'), coalesce(T('Title'), ''))` is `true` → **Terminate** (Succeeded) |
| 6 | `Get duplicate` | Get items | List `App-Technology Map` · Filter `Title eq '@{outputs('Key')}' and ID ne @{T('ID')}` · Top 1 |
| 7 | `Duplicate?` | Condition | `empty(body('Get_duplicate')?['value'])` is `false` |
| 7.1 | *(Yes)* `Delete item` | SharePoint · Delete item | List `App-Technology Map`, Id `T('ID')` |
| 7.2 | *(Yes)* `Send email` | Send an email (V2) | To `T('Author/Email')` (test mode: TestRecipient) · Subject `[SCBX App Registry] Duplicate mapping removed — @{outputs('Key')}` · Body: `This application–technology pair already exists. Your new row was removed. Existing row: <a href="@{concat(outputs('Config')?['SiteUrl'], '/Lists/AppTechMap/DispForm.aspx?ID=', first(body('Get_duplicate')?['value'])?['ID'])}">@{outputs('Key')}</a>` |
| 7.3 | *(No)* `MERGE title` | HTTP to SharePoint | `.../Lists/AppTechMap')/items(@{T('ID')})` · Body `{"__metadata":{"type":"SP.Data.AppTechMapListItem"},"Title":"@{outputs('Key')}"}` |

F4d needs Config (Common §3) only for `SiteUrl` and `NotifyMode`. Add it at the top.

## Tests

| Test | Steps | Expected |
|---|---|---|
| T15 | Grid view: paste 10 new application rows with App ID blank | IDs `APP-<n+1>` … `APP-<n+10>`, all distinct; `LastAppNo` = n+10 |
| T16 | Edit only Last Reviewed on an app | Next Review Due = +365; version history shows the owner's edit plus **one** flow update |
| T17 | Add map row APP-901 + TEC-903 again | New row deleted; creator emailed; no failure alert |
| Loop check | Edit 50 items in a row | Each item has at most one extra version from the flow; the flow is not triggered by its own updates |

### If blank App IDs collide (G1 check)

If SharePoint rejects a second new item with a blank App ID ("value must be unique"), turn off *Enforce unique values* on `AppID`, `TechID`, and `LicenseID`. Then add this step after step 3 in F4a/b/c: Get items filter `AppID eq '<new id>'` and, if found, increment again. Concurrency 1 still prevents races.
