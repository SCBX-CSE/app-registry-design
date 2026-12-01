# 02 — Data collection, import and test data

> **No PowerShell?** Use the **F8 import flow**: [`Import-Flow-F8.md`](Import-Flow-F8.md), with `test-data/AppRegistry_TestData.xlsx` for the tests. The PowerShell import below is the alternative.

Covers breakdown tasks AR-30 to AR-35.

| File | Purpose |
|---|---|
| `AppRegistry_Data_Collection_Template.xlsx` | Template to send to owners and Procurement (AR-30, AR-31) |
| `Import-AppRegistryData.ps1` | Validates the filled template and loads it into the lists (AR-34) |
| `test-data/*.csv`, `test-data/AppRegistry_TestData.xlsx` | Test records for T1–T20 on the **test site**. Dates are relative (`TODAY+89`). The xlsx is used by F8 |
| `Import-Flow-F8.md` | No-PowerShell import flow |
| `tools/make_template.py` | Regenerates the template and the test workbook (maintainers only) |

## 1. Collect

1. Copy the template. Pre-fill the **Applications** sheet from the existing SCBX Port application list, so owners only confirm and complete their rows.
2. Fill **Units** and **Vendors** first. The other sheets pick from them.
3. Send the template. Give the Applications and AppTechMap sheets to owners, the Licenses sheet to Procurement and license owners, and the **LicenseFinancials** sheet to Procurement/Finance only.
4. Merge the returned files into one workbook.

How to fill in the template:

- Red headers are required and blue headers are optional. Hover over a header for guidance. The **Instructions** sheet has the field dictionary.
- Leave IDs blank for new items. The import assigns the next `APP-###`, `TEC-###`, or `LIC-###`. Map rows must use explicit IDs, so assign IDs before filling AppTechMap.
- Multiple values are separated by `;`. This applies to ConsumingEntities, RelatedAppIDs, and Environment.

## 2. Validate (offline, no connection needed)

```powershell
Install-Module ImportExcel -Scope CurrentUser      # once; or save each sheet as CSV (UTF-8) into a folder
./Import-AppRegistryData.ps1 -DataPath ./AppRegistry_Data.xlsx -ValidateOnly
```

Validation checks:

- required fields;
- choice values;
- ID format and duplicates;
- references (TechID, AppID, Vendor, Unit);
- dates and numbers;
- email format;
- duplicate map pairs.

Warnings (for example, a vendor not on the Vendors sheet, or a Critical app without RTO) don't stop the import.

## 3. Import

```powershell
./Import-AppRegistryData.ps1 -SiteUrl https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry `
    -ClientId <client-id> -DataPath ./AppRegistry_Data.xlsx
```

- **Import before switching flow F4 on.** The script sets `Completeness`, `NextReviewDate` (= LastReviewDate + 365), and `CriticalityConfirmed = No` itself, using the same rules as F4.
- Records whose ID already exists in the list are **skipped, not updated**. You can safely re-run it after fixing a failed row. To change existing records, edit them in the list.
- Every owner email must resolve to a user, or the import stops before writing anything.
- After the import, the `Config` counters `LastAppNo`, `LastTechNo`, and `LastLicenseNo` are set to the highest number used, so F4 continues from there (R4).
- A later import file must include the Technology and Applications rows it references (existing ones are skipped), because validation runs offline.

## 4. Test data (test site only)

```powershell
./Import-AppRegistryData.ps1 -SiteUrl https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry-Test `
    -ClientId <client-id> -DataPath ./test-data `
    -Replace @{ '{OWNER1}' = '<your email>'; '{OWNER2}' = '<colleague email>'; '{DISABLED_USER}' = '<disabled test account>' }
```

`{DISABLED_USER}` must be a real test account that IAM has **disabled** in Entra ID (needed for T18). `TODAY±N` dates are resolved in Bangkok time when you import, so run the flow tests soon after importing, or re-import into a fresh test site.

| Record | Test | What to check after F1 / F2 / F6 runs |
|---|---|---|
| LIC-901 (expires in 89 days) | T1 | One 90-day email; log key `LIC-901\|90`; status → Renewal Planning |
| LIC-902 (61 days) | T2 | Run F1, then set Expiry Date to TODAY+58 and run F1 again: the 60-day email is sent |
| LIC-903 on TEC-903 (25 days) | T3 | 30-day email lists APP-901 (**Critical**), APP-902, APP-903, and CCs their Technical Owners |
| LIC-904 (Renewed) | T4 | No email |
| LIC-905 (expired 3 days ago) | T5, T12 | First expired email; status → Expired; repeats only on Mondays with key `LIC-905\|EXPIRED\|W<monday>` |
| LIC-906 (120-day notice, 150 days) | T10 | NOTICE email once (notice deadline in 30 days) |
| LIC-907 (auto-renew, 60 days) | T13 | 60-day email with auto-renew wording |
| LIC-908 (20 days, new) | T19 | Only the 30-day email; no 90 or 60 |
| LIC-909 (45 days) | T11 | Run F1 on 10 days (or 10 manual runs): version history shows one band update only |
| LIC-910 (Domain, 200 days) | — | No email; band stays Healthy |
| APP-904 (review overdue 31 days) | T14 | F2 email CCs the Unit Head; listed in the F5 digest |
| APP-905 (disabled Technical Owner) | T18 | F6 sets Owner Issue = Yes; Unit Head emailed; appears in the Power BI Governance page |
| TEC-901 / TEC-902 (EoS in 150 / 80 days) | F5, F6 | Listed in the digest; TechOwner gets the EoS email (TEC-902 marked urgent) |

Tests that are done by hand rather than with data:

| Test | How |
|---|---|
| T6, T16 | Edit APP-901 Last Reviewed to today, then check Next Review Due and the version history |
| T7, T20 | Sign in as a Reader and as a Contributor test user |
| T8 | Delete then restore an item from the site recycle bin |
| T9 | Refresh Power BI and compare the counts with the list views, at about 06:30 Bangkok time |
| T15 | Quick-edit (grid view): paste 10 new application rows at once, then check for 10 distinct IDs |
| T17 | Add a map row APP-901 + TEC-903 again |
