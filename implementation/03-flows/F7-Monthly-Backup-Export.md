# F7 — Monthly Backup Export

Design v0.2 §7.7, §11 · Breakdown AR-47

## Behaviour

On the 1st of each month at 06:00, the flow exports every registry list to CSV in the restricted `Registry Backups` library, in a folder named `yyyy-MM`. Folders older than 12 months are sent to the recycle bin.

Person and lookup columns are exported as IDs (for example `BusinessOwnerId`, `TechnologyId`). Together with the exported reference lists, that's enough to rebuild relationships. Day-to-day restores use the recycle bin and version history (T8). This export protects against bulk corruption.

## Trigger

**Recurrence**: Interval 1, Frequency Month, Start time `2026-12-01T06:00:00`, Time zone Bangkok.

## Steps (inside `Scope Try`)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | Config, `Today` | — | Common §3, §4 |
| 2 | `Folder` | Compose | `formatDateTime(outputs('Today'), 'yyyy-MM')` |
| 3 | `Lists` | Compose | `createArray('Applications', 'Technology', 'Licenses', 'AppTechMap', 'RefUnits', 'RefVendors', 'Config', 'NotificationLog', 'LicenseFinancials')` (omit `LicenseFinancials` if O4 = Option B) |
| 4 | `For each list` | Apply to each | `outputs('Lists')` |
| 4.1 | `Read list` | Send an HTTP request to SharePoint | Method `GET` · Uri `_api/web/GetList('@{SiteRel}/Lists/@{items('For_each_list')}')/items?$top=5000` · Header `Accept: application/json;odata=nometadata` |
| 4.2 | `CSV` | Create CSV table | From `body('Read_list')?['value']` · Columns Automatic |
| 4.3 | `Save` | SharePoint · Create file | Site `SiteUrl` · Folder Path `/RegistryBackups/@{outputs('Folder')}` · File Name `@{items('For_each_list')}.csv` · File Content `body('CSV')` |
| 5 | `Old folders` | Send an HTTP request to SharePoint | `GET` · Uri `_api/web/GetFolderByServerRelativeUrl('@{SiteRel}/RegistryBackups')/Folders?$select=Name,ServerRelativeUrl` · Accept nometadata |
| 6 | `Cutoff` | Compose | `formatDateTime(addToTime(outputs('Today'), -12, 'Month'), 'yyyy-MM')` |
| 7 | `Expired folders` | Filter array | From `body('Old_folders')?['value']` · `@and(not(equals(item()?['Name'], 'Forms')), less(item()?['Name'], outputs('Cutoff')))` |
| 8 | `For each old folder` | Apply to each | HTTP to SharePoint `POST` · Uri `_api/web/GetFolderByServerRelativeUrl('@{items('For_each_old_folder')?['ServerRelativeUrl']}')/recycle()` · Accept nometadata |

Create file creates the month folder if it doesn't exist. If a file already exists (a re-run in the same month), Create file fails. Either delete that month's folder before re-running, or add a "Get file metadata using path" plus "Update file" branch.

## Tests

- Run it manually: the `RegistryBackups/<yyyy-MM>` folder holds 9 CSVs, and the row counts match the list item counts.
- Open `Applications.csv` in Excel: it shows the `AppID`, `Title`, and `BusinessOwnerId` columns.
- Only Admins (read) and the service account can open the library.
