# F8: Import from Excel (no PowerShell)

This flow replaces `Import-AppRegistryData.ps1`. It reads the collection workbook from the registry site and creates the list items, using the same rules as the import script and F4. Breakdown AR-34.

## How it works

- Run it **once per sheet**, in this order: `Units`, `Vendors`, `Technology`, `Applications`, `Licenses`, `AppTechMap`, `LicenseFinancials`. Each sheet needs the sheets before it to be loaded, because of lookups.
- Rows whose ID (or map key) already exists in the list are **skipped**, so re-running is safe.
- Rows that are missing a required value, or that reference something that doesn't exist (for example a Vendor not yet loaded), are **not imported**. They are listed in the run's `Report`.
- Every owner email is resolved to a site user (`ensureuser`) **before anything is written**. An unknown email stops the run at that step, with no partial import.
- **IDs must be filled in** in the workbook (`APP-001`, `TEC-001`, `LIC-001`). This differs from the script, which assigns them. Number them in Excel before the import. After each Technology, Applications and Licenses run, the flow sets the `Config` counter (`LastTechNo`, and so on) to the highest number imported.
- **Keep F4 off during the import.** The flow already sets `Completeness` and `NextReviewDate`, and F4 would add one run per item.
- **Validation:** the workbook's drop-downs validate the choice values. The flow checks required fields and references. SharePoint doesn't reject an invalid choice value written through the API, so keep the drop-downs.

## Prepare

1. Fill in the workbook. Each sheet is an Excel **table** (`tblUnits`, `tblApplications`, and so on). Type or paste directly below the last row so the table grows. For test data, use `test-data/AppRegistry_TestData.xlsx`, after replacing `{OWNER1}`, `{OWNER2}` and `{DISABLED_USER}` with real test accounts (Excel → *Find & Replace* → *Replace All*, *Within: Workbook*).
2. Upload it to the registry site: `Documents/Registry Setup/AppRegistry_Data.xlsx`.
3. Set the site time zone to Bangkok first (setup-flow README P4).

## Trigger and top-level actions

Patterns and abbreviations are defined in [`../03-flows/00-Common-Setup-and-Patterns.md`](../03-flows/00-Common-Setup-and-Patterns.md): `SiteUrl` and `SiteRel` Composes, the H-get/H-post/H-merge headers, and HTTP to SharePoint.

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | Trigger | **Manually trigger a flow** | *Text* `Sheet` with a **drop-down of options**: Units, Vendors, Technology, Applications, Licenses, AppTechMap, LicenseFinancials · *Number* `Skip` (optional) · *Number* `Take` (optional) |
| 2 | `SiteUrl`, `SiteRel` | Compose | Common §1 (package route) |
| 3 | `Sheet` | Compose | trigger `Sheet` |
| 4 | `Today` | Compose | Common §4 |
| 5 | Initialize variables | | `UserIds` Object `{}` · `Report` Array `[]` · `Created` Integer `0` · `NewId` Integer `0` |
| 6 | `List rows` | Excel Online (Business) · **List rows present in a table** | Location: the registry site · Document Library: Documents · File: `/Registry Setup/AppRegistry_Data.xlsx` · Table: custom value `concat('tbl', outputs('Sheet'))` · **DateTime Format: ISO 8601** · Settings → Pagination **On, 5000** |
| 7 | `KeyCol` | Compose | `if(equals(outputs('Sheet'),'Units'),'UnitName', if(equals(outputs('Sheet'),'Vendors'),'VendorName', if(equals(outputs('Sheet'),'Technology'),'TechID', if(equals(outputs('Sheet'),'Applications'),'AppID', if(equals(outputs('Sheet'),'Licenses'),'LicenseID', if(equals(outputs('Sheet'),'AppTechMap'),'AppID','LicenseID'))))))` |
| 8 | `Rows` | Filter array | From `body('List_rows')?['value']` · `@not(empty(item()?[outputs('KeyCol')]))` |
| 9 | `Batch` | Compose | `take(skip(body('Rows'), int(coalesce(triggerBody()?['number'], 0))), int(coalesce(triggerBody()?['number_1'], 5000)))`. Pick the two number inputs from dynamic content |

### Indexes of existing items (key → SharePoint ID)

Build each index with the same three actions. `<Name>`, `<ListUrl>` and `<KeyField>` come from the table that follows.

| Action | Type | Settings |
|---|---|---|
| `Get <Name>` | HTTP · GET | `_api/web/GetList('@{outputs('SiteRel')}/Lists/<ListUrl>')/items?$select=Id,<KeyField>&$top=5000` · H-get |
| `Sel <Name>` | Select (text) | From `body('Get_<Name>')?['value']` · `concat('"', toLower(replace(coalesce(item()?['<KeyField>'], ''), '"', '')), '":', string(item()?['Id']))` |
| `<Name>` | Compose | `json(concat('{', join(body('Sel_<Name>'), ','), '}'))` |

| `<Name>` | `<ListUrl>` | `<KeyField>` |
|---|---|---|
| `UnitIdx` | `RefUnits` | `Title` |
| `VendorIdx` | `RefVendors` | `Title` |
| `TechIdx` | `Technology` | `TechID` |
| `AppIdx` | `Applications` | `AppID` |
| `LicIdx` | `Licenses` | `LicenseID` |
| `MapIdx` | `AppTechMap` | `Title` |
| `FinIdx` | `LicenseFinancials` | `Title` |

Skip `FinIdx` if `License_Financials` wasn't created (cost option B). Then use: `contains(outputs('UnitIdx'), toLower(<name>))` to test whether a key exists, and `outputs('UnitIdx')?[toLower(<name>)]` to get its SharePoint ID.

### Resolve users (before any write)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| U1 | `Sel emails` | Select (text) | From `outputs('Batch')` · `concat(coalesce(item()?['UnitHeadEmail'],''), ';', coalesce(item()?['BusinessOwnerEmail'],''), ';', coalesce(item()?['TechnicalOwnerEmail'],''), ';', coalesce(item()?['TechOwnerEmail'],''), ';', coalesce(item()?['LicenseOwnerEmail'],''), ';', coalesce(item()?['RenewalOwnerEmail'],''))` |
| U2 | `Emails raw` | Filter array | From `split(toLower(join(body('Sel_emails'), ';')), ';')` · `@not(empty(trim(item())))` |
| U3 | `For each email` | Apply to each | `union(body('Emails_raw'), body('Emails_raw'))` |
| U3.1 | `Ensure user` | HTTP · POST | `_api/web/ensureuser` · H-post · Body `{"logonName":"i:0#.f\|membership\|@{trim(items('For_each_email'))}"}` |
| U3.2 | `tmp_user` → Set `UserIds` | Compose, Set variable | `setProperty(variables('UserIds'), trim(items('For_each_email')), body('Ensure_user')?['d']?['Id'])` |

## Expression helpers used in the Select maps

Within a Select, `item()` is the Excel row. Write these out in full. They are abbreviated here.

| Helper | Expression | Result |
|---|---|---|
| `S(c)` | `if(empty(item()?['c']), null, item()?['c'])` | text or null |
| `D(c)` | `if(empty(item()?['c']), null, if(startsWith(toUpper(item()?['c']), 'TODAY'), concat(formatDateTime(addDays(outputs('Today'), int(if(equals(length(item()?['c']), 5), '0', replace(substring(item()?['c'], 5), '+', '')))), 'yyyy-MM-dd'), 'T12:00:00Z'), concat(substring(item()?['c'], 0, 10), 'T12:00:00Z')))` | date at noon UTC (handles `TODAY+89` test values) |
| `N(c)` | `if(empty(item()?['c']), null, float(item()?['c']))` | number |
| `B(c)` | `contains(createArray('yes','y','true','1'), toLower(coalesce(item()?['c'], '')))` | true/false |
| `U(c)` | `if(empty(item()?['c']), null, variables('UserIds')?[toLower(trim(item()?['c']))])` | user ID |
| `X(idx, c)` | `if(empty(item()?['c']), null, outputs('idx')?[toLower(item()?['c'])])` | lookup ID |
| `M(c)` | `if(empty(item()?['c']), null, setProperty(json('{"__metadata":{"type":"Collection(Edm.String)"}}'), 'results', split(replace(item()?['c'], '; ', ';'), ';')))` | multi-choice |
| `W(c)` | `if(empty(item()?['c']), null, setProperty(setProperty(json('{"__metadata":{"type":"SP.FieldUrlValue"}}'), 'Url', item()?['c']), 'Description', item()?['c']))` | hyperlink |
| `T(entity)` | `json('{"type":"SP.Data.<entity>ListItem"}')` | `__metadata` value |

## Switch on `outputs('Sheet')`: one case per sheet

Every case uses the same five steps:

1. **`Missing`** (Filter array, from `outputs('Batch')`): rows failing the required or reference check. Then **Append to array variable** `Report` = `concat(outputs('Sheet'), ': ', string(length(body('Missing'))), ' rows not imported: ', join(<Select of key column over body('Missing')>, ', '))`.
2. **`Complete`** (Filter array): the same condition wrapped in `not(...)`, plus *not already in the index*.
3. **`Bodies`** (Select, key/value mode, from `body('Complete')`): the map in the table below.
4. **`For each body`**: HTTP · POST `_api/web/GetList('@{outputs('SiteRel')}/Lists/<ListUrl>')/items` · H-post · Body `items('For_each_body')`, then **Increment variable** `Created`.
5. **Report**: Append `concat(outputs('Sheet'), ': ', string(variables('Created')), ' created; ', string(sub(length(outputs('Batch')), add(length(body('Missing')), variables('Created')))), ' already existed')`.

### Case `Units` (ListUrl `RefUnits`)

- **Missing:** `@empty(item()?['UnitName'])`, which never happens after `Rows`.
- **Complete:** `@not(contains(outputs('UnitIdx'), toLower(item()?['UnitName'])))`

| Key | Value |
|---|---|
| `__metadata` | `T(RefUnits)` |
| `Title` | `item()?['UnitName']` |
| `UnitHeadId` | `U(UnitHeadEmail)` |

### Case `Vendors` (ListUrl `RefVendors`)

- **Complete:** `@not(contains(outputs('VendorIdx'), toLower(item()?['VendorName'])))`

| Key | Value |
|---|---|
| `__metadata` | `T(RefVendors)` |
| `Title` | `item()?['VendorName']` |
| `AccountManager` | `S(AccountManager)` |
| `SupportContact` | `S(SupportContact)` |
| `Remarks` | `S(Remarks)` |

### Case `Technology` (ListUrl `Technology`)

- **Missing:** `@or(empty(item()?['TechID']), empty(item()?['ProductName']), empty(item()?['TechType']), empty(item()?['TechOwnerEmail']), not(contains(outputs('VendorIdx'), toLower(coalesce(item()?['Vendor'], '-')))))`
- **Complete:** `@and(not(<Missing condition>), not(contains(outputs('TechIdx'), toLower(item()?['TechID']))))`

| Key | Value |
|---|---|
| `__metadata` | `T(Technology)` |
| `TechID` | `item()?['TechID']` |
| `Title` | `item()?['ProductName']` |
| `VendorId` | `X(VendorIdx, Vendor)` |
| `TechType` | `item()?['TechType']` |
| `Version` | `S(Version)` |
| `EndOfSupportDate` | `D(EndOfSupportDate)` |
| `TechOwnerId` | `U(TechOwnerEmail)` |
| `Standard` | `S(Standard)` |
| `Remarks` | `S(Remarks)` |
| `Completeness` | `100` (all 5 checks are required here) |

**After the loop, update the counter.** This step is repeated for Applications and Licenses with their own key and prefix.

| Action | Type | Settings |
|---|---|---|
| `Nos` | Select (text) | From `body('Complete')` · `int(last(split(item()?['TechID'], '-')))` |
| `Get counter` | HTTP · GET | `_api/web/GetList('@{outputs('SiteRel')}/Lists/Config')/items?$filter=Title eq 'LastTechNo'&$select=Id,ConfigValue` · H-get |
| `Higher?` | Condition | `and(not(empty(body('Nos'))), greater(max(body('Nos')), int(first(body('Get_counter')?['value'])?['ConfigValue'])))` |
| *(Yes)* `Set counter` | HTTP · MERGE | `_api/web/GetList('@{outputs('SiteRel')}/Lists/Config')/items(@{first(body('Get_counter')?['value'])?['Id']})` · Body `{"__metadata":{"type":"SP.Data.ConfigListItem"},"ConfigValue":"@{max(body('Nos'))}"}` |

### Case `Applications` (ListUrl `Applications`)

- **Missing:** `@or(empty(item()?['AppID']), empty(item()?['ApplicationName']), empty(item()?['Description']), empty(item()?['BusinessOwnerEmail']), empty(item()?['TechnicalOwnerEmail']), empty(item()?['SupportGroup']), empty(item()?['Criticality']), empty(item()?['Lifecycle']), empty(item()?['HostingModel']), empty(item()?['DataClassification']), empty(item()?['InternetFacing']), empty(item()?['LastReviewDate']), not(contains(outputs('UnitIdx'), toLower(coalesce(item()?['OwningUnit'], '-')))))`
- **Complete:** `@and(not(<Missing>), not(contains(outputs('AppIdx'), toLower(item()?['AppID']))))`

| Key | Value |
|---|---|
| `__metadata` | `T(Applications)` |
| `AppID` | `item()?['AppID']` |
| `Title` | `item()?['ApplicationName']` |
| `Description` | `item()?['Description']` |
| `BusinessOwnerId` | `U(BusinessOwnerEmail)` |
| `TechnicalOwnerId` | `U(TechnicalOwnerEmail)` |
| `SupportGroup` | `item()?['SupportGroup']` |
| `OwningUnitId` | `X(UnitIdx, OwningUnit)` |
| `Criticality` | `item()?['Criticality']` |
| `CriticalityConfirmed` | `false` |
| `Lifecycle` | `item()?['Lifecycle']` |
| `HostingModel` | `item()?['HostingModel']` |
| `CloudAccountRef` | `S(CloudAccountRef)` |
| `DataClassification` | `item()?['DataClassification']` |
| `InternetFacing` | `B(InternetFacing)` |
| `RTO` | `N(RTO)` |
| `RPO` | `N(RPO)` |
| `DRAvailable` | `S(DRAvailable)` |
| `ConsumingEntities` | `M(ConsumingEntities)` |
| `RepoURL` | `W(RepoURL)` |
| `DocURL` | `W(DocURL)` |
| `GoLiveDate` | `D(GoLiveDate)` |
| `RetirementDate` | `D(RetirementDate)` |
| `LastReviewDate` | `D(LastReviewDate)` |
| `NextReviewDate` | `concat(formatDateTime(addDays(substring(D(LastReviewDate), 0, 10), 365), 'yyyy-MM-dd'), 'T12:00:00Z')` |
| `Completeness` | `div(add(mul(sub(15, length(concat(if(and(contains(createArray('Critical','High'), item()?['Criticality']), empty(item()?['RTO'])), '1', ''), if(and(contains(createArray('Critical','High'), item()?['Criticality']), empty(item()?['RPO'])), '1', ''), if(and(equals(item()?['Lifecycle'], 'Retiring'), empty(item()?['RetirementDate'])), '1', '')))), 100), 7), 15)` |
| `Remarks` | `S(Remarks)` |

The Completeness value works like this. The 12 required checks always pass for imported rows (Missing removed the rest). The expression counts the 3 conditional checks that fail and applies F4's rounding `(n×100 + 7) div 15`. Counter: `LastAppNo`, prefix column `AppID`.

### Case `Licenses` (ListUrl `Licenses`)

Run in batches if you have more than about 200 licenses (`Skip` 0 / `Take` 200, then `Skip` 200, and so on) to stay well inside the daily request limit.

- **Missing:** `@or(empty(item()?['LicenseID']), empty(item()?['Title']), empty(item()?['ItemType']), empty(item()?['StartDate']), empty(item()?['ExpiryDate']), empty(item()?['NoticePeriodDays']), empty(item()?['AutoRenew']), empty(item()?['LicenseOwnerEmail']), empty(item()?['RenewalOwnerEmail']), empty(item()?['RenewalStatus']), not(contains(outputs('VendorIdx'), toLower(coalesce(item()?['Vendor'], '-')))), and(not(empty(item()?['TechID'])), not(contains(outputs('TechIdx'), toLower(coalesce(item()?['TechID'], '-'))))))`
- **Complete:** `@and(not(<Missing>), not(contains(outputs('LicIdx'), toLower(item()?['LicenseID']))))`

| Key | Value |
|---|---|
| `__metadata` | `T(Licenses)` |
| `LicenseID` | `item()?['LicenseID']` |
| `Title` | `item()?['Title']` |
| `ItemType` | `item()?['ItemType']` |
| `TechnologyId` | `X(TechIdx, TechID)` |
| `VendorId` | `X(VendorIdx, Vendor)` |
| `LicenseModel` | `S(LicenseModel)` |
| `Quantity` | `N(Quantity)` |
| `StartDate` | `D(StartDate)` |
| `ExpiryDate` | `D(ExpiryDate)` |
| `NoticePeriodDays` | `N(NoticePeriodDays)` |
| `AutoRenew` | `B(AutoRenew)` |
| `ContractRef` | `S(ContractRef)` |
| `LicenseOwnerId` | `U(LicenseOwnerEmail)` |
| `RenewalOwnerId` | `U(RenewalOwnerEmail)` |
| `RenewalStatus` | `item()?['RenewalStatus']` |
| `Remarks` | `S(Remarks)` |
| `Completeness` | `if(or(contains(createArray('Domain','Cloud Commitment'), item()?['ItemType']), not(empty(item()?['TechID']))), 100, 91)` (10 of 11 checks pass when the TechID is missing) |
| `_related` | `coalesce(item()?['RelatedAppIDs'], '')`. A helper value that is removed before posting |

Inside `For each body` for this case:

| # | Action | Type | Settings |
|---|---|---|---|
| a | `Body` | Compose | `removeProperty(items('For_each_body'), '_related')` |
| b | `Create` | HTTP · POST | items endpoint · Body `outputs('Body')` |
| c | `Has related?` | Condition | `empty(items('For_each_body')?['_related'])` is `false` |
| c1 | *(Yes)* `Related ids` | Select (text) | From `split(replace(items('For_each_body')?['_related'], '; ', ';'), ';')` · `outputs('AppIdx')?[toLower(trim(item()))]` |
| c2 | *(Yes)* `Set related` | HTTP · MERGE | `.../Lists/Licenses')/items(@{body('Create')?['d']?['Id']})` · Body `{"__metadata":{"type":"SP.Data.LicensesListItem"},"RelatedApplicationId":{"results":@{body('Related_ids')}}}` |

Counter: `LastLicenseNo`, column `LicenseID`.

### Case `AppTechMap` (ListUrl `AppTechMap`)

- **Missing:** `@or(not(contains(outputs('AppIdx'), toLower(coalesce(item()?['AppID'], '-')))), not(contains(outputs('TechIdx'), toLower(coalesce(item()?['TechID'], '-')))))`
- **Complete:** `@and(not(<Missing>), not(contains(outputs('MapIdx'), toLower(concat(item()?['AppID'], '-', item()?['TechID'])))))`

| Key | Value |
|---|---|
| `__metadata` | `T(AppTechMap)` |
| `Title` | `concat(item()?['AppID'], '-', item()?['TechID'])` |
| `ApplicationId` | `X(AppIdx, AppID)` |
| `TechnologyId` | `X(TechIdx, TechID)` |
| `Environment` | `M(Environment)` |
| `UsageNote` | `S(UsageNote)` |

Duplicate pairs within the same workbook are created once only if you de-duplicate them in Excel first. Excel → *Data → Remove Duplicates* on AppID + TechID.

### Case `LicenseFinancials` (ListUrl `LicenseFinancials`)

- **Missing:** `@not(contains(outputs('LicIdx'), toLower(coalesce(item()?['LicenseID'], '-'))))`
- **Complete:** `@and(not(<Missing>), not(contains(outputs('FinIdx'), toLower(item()?['LicenseID']))))`

| Key | Value |
|---|---|
| `__metadata` | `T(LicenseFinancials)` |
| `Title` | `item()?['LicenseID']` |
| `AnnualCost` | `N(AnnualCostTHB)` |
| `ContractDoc` | `W(ContractDocLink)` |
| `Remarks` | `S(Remarks)` |

## End of run

| Action | Type | Settings |
|---|---|---|
| `Report` | Compose | `variables('Report')` |

Open the run history to read it. You can also add **Send an email (V2)** to yourself with `join(variables('Report'), '<br>')`.

## Checks

- Test workbook, run in sheet order. The counts match the CSVs: 2 units, 4 vendors, 4 technology items, 6 applications, 10 licenses, 6 map rows, 2 financial rows.
- LIC-905's *Related Application* shows APP-901, and LIC-910's shows APP-903.
- Re-run `Applications`: 0 created, 6 already existed.
- The `Config` counters are `LastAppNo = 906`, `LastTechNo = 904`, `LastLicenseNo = 910`.
- APP-906 (Critical, no RTO/RPO) has Completeness 87: (13×100 + 7) div 15 = 87.
