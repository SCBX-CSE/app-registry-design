# Setup flow (no PowerShell): F0 Provision Registry

This creates the same lists, columns, views, formatting and config as `Provision-AppRegistry.ps1`, using a Power Automate flow instead. No PowerShell, app registration or admin consent is needed. The flow runs with **your own** permissions, so you must be an **owner of the target site**.

| File | Purpose |
|---|---|
| `registry-definition.json` | Everything the flow creates: 10 lists, 77 columns (as SharePoint field XML), 11 views, column formatting, config seed. Upload it to the target site |
| `tools/build_definition.py` | Generates the JSON. Only needed if you change the data model. It mirrors the PowerShell script, so keep the two in step |
| This README | F0 build sheet (§3) and the manual permission steps (§5) |

## 1. How you use it

```
Personal test tenant (Business Basic)              SCBX tenant
────────────────────────────────────              ───────────
1 Create a test site                                5 Create the registry site (site owner = you)
2 Upload registry-definition.json                   6 Upload registry-definition.json
3 Build F0 (§3), run it, check (§4)                 7 Import the F0 package, pick your connection,
4 Export F0: My flows → … → Export → Package (.zip)    run it with the SCBX site URL, check (§4)
                                                     8 Manual steps (§5)
```

Only the **flow definition and test data** go into your personal tenant. Never put real SCBX application, license or cost data there.

Use the **legacy package** route (Export → Package (.zip), then My flows → Import → Import package (Legacy)). It doesn't need Dataverse or a solution, so it works in a Business Basic tenant and in the SCBX default environment. You need the *Environment Maker* role in the SCBX environment to import, which is usually allowed in the default environment.

## 2. Before you run it

1. Create the site: SharePoint → *Create site* → **Team site**. If offered, choose *without a Microsoft 365 group*; otherwise a group-connected team site also works. Name it, for example, `SCBX-AppRegistry`.
2. Upload `registry-definition.json` to the site's **Documents** library, in a folder `Registry Setup`. The path is then `/Shared Documents/Registry Setup/registry-definition.json`.
3. Note the **site URL** (`https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry`) and the **relative URL** (`/sites/SCBX-AppRegistry`).

## 3. F0 build sheet

Read [`../../03-flows/00-Common-Setup-and-Patterns.md`](../../03-flows/00-Common-Setup-and-Patterns.md) first for naming conventions. Every HTTP action is **SharePoint → Send an HTTP request to SharePoint** with Site Address = custom value `outputs('SiteUrl')`.

Header sets used below:

- **H-get**: `Accept: application/json;odata=nometadata`
- **H-post**: `Accept: application/json;odata=verbose`, `Content-Type: application/json;odata=verbose`
- **H-merge**: H-post plus `IF-MATCH: *` and `X-HTTP-Method: MERGE`

`LID` below means `variables('CurrentListId')`.

### 3.1 Trigger and top-level actions

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | Trigger | **Manually trigger a flow** | Inputs: *Text* `Site URL`, *Text* `Site relative URL`, *Email* `Escalation DL`, *Email* `Test recipient`, *Yes/No* `Create License_Financials` |
| 2 | `SiteUrl` | Compose | trigger `Site URL` (dynamic content) |
| 3 | `SiteRel` | Compose | trigger `Site relative URL` |
| 4 | `EscDL`, `TestTo`, `WithFin` | Compose ×3 | the other three trigger inputs |
| 5 | Initialize variable | `ListIds` | Object, `{}` |
| 6 | Initialize variable | `CurrentListId` | String, empty |
| 7 | Initialize variable | `ViewId` | String, empty |
| 8 | `Get definition` | SharePoint · **Get file content using path** | Site Address `outputs('SiteUrl')` · File Path `/Shared Documents/Registry Setup/registry-definition.json` · **Infer Content Type = No** |
| 9 | `Def` | Compose | `json(base64ToString(body('Get_definition')?['$content']))` |
| 10 | `Lists to create` | Filter array | From `outputs('Def')?['lists']` · `@or(empty(item()?['optional']), equals(outputs('WithFin'), true))` |
| 11 | `For each list` | Apply to each | `body('Lists_to_create')` (concurrency off). Below, `L` = `items('For_each_list')` |
| 12 | `For each config` | Apply to each | `outputs('Def')?['config']` (see §3.6) |
| 13 | `Done` | Compose | `variables('ListIds')`. Shows the list GUIDs in the run history |

If **Get file content using path** isn't allowed, paste the whole JSON file into a Compose named `Def` instead of steps 8–9. It is about 50 KB.

### 3.2 Inside `For each list`: create or find the list

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 11.1 | `Find list` | HTTP · GET | Uri `_api/web/lists?$filter=EntityTypeName eq '@{L?['entityTypeName']}'&$select=Id` · H-get |
| 11.2 | `Missing?` | Condition | `empty(body('Find_list')?['value'])` is `true` |
| 11.2a | *(Yes)* `Create list` | HTTP · POST | Uri `_api/web/lists` · H-post · Body `{"__metadata":{"type":"SP.List"},"BaseTemplate":@{L?['template']},"Title":"@{L?['key']}","AllowContentTypes":true}` |
| 11.2b | *(Yes)* Set variable | `CurrentListId` | `body('Create_list')?['d']?['Id']` |
| 11.2c | *(No)* Set variable | `CurrentListId` | `first(body('Find_list')?['value'])?['Id']` |
| 11.3 | `tmp_ids` → Set `ListIds` | Compose, Set variable | `setProperty(variables('ListIds'), L?['key'], variables('CurrentListId'))` |
| 11.4 | `List settings` | HTTP · POST (MERGE) | Uri `_api/web/lists(guid'@{LID}')` · H-merge · Body `{"__metadata":{"type":"SP.List"},"Title":"@{L?['title']}","EnableVersioning":true,"MajorVersionLimit":500,"OnQuickLaunch":@{if(equals(L?['quickLaunch'], true), 'true', 'false')}}` |

The list is created with its short key as the title (for example `Licenses`), which fixes the URL (`Lists/Licenses`) that the other flows rely on. Step 11.4 then renames it (`Licenses & Contracts`).

### 3.3 Title column

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 11.5 | `Has title field?` | Condition | `empty(L?['titleField'])` is `false` (libraries are skipped) |
| 11.5a | `Title rename` | HTTP · MERGE | Uri `_api/web/lists(guid'@{LID}')/fields/getbyinternalnameortitle('Title')` · H-merge · Body `{"__metadata":{"type":"SP.Field"},"Title":"@{L?['titleField']?['title']}","Required":@{if(equals(L?['titleField']?['required'], true), 'true', 'false')}}` |
| 11.5b | `Index?` | Condition | `or(equals(L?['titleField']?['unique'], true), equals(L?['titleField']?['indexed'], true))` → *(Yes)* HTTP MERGE same Uri, Body `{"__metadata":{"type":"SP.Field"},"Indexed":true}` |
| 11.5c | `Unique?` | Condition | `equals(L?['titleField']?['unique'], true)` → *(Yes)* HTTP MERGE same Uri, Body `{"__metadata":{"type":"SP.Field"},"EnforceUniqueValues":true}` |
| 11.5d | `Hide?` | Condition | `equals(L?['titleField']?['hideOnForms'], true)` → *(Yes)* two HTTP POSTs (H-post, no body): `.../fields/getbyinternalnameortitle('Title')/setshowinnewform(false)` and `.../setshowineditform(false)` |

### 3.4 Columns

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 11.6 | `For each field` | Apply to each | `L?['fields']`. Below, `F` = `items('For_each_field')` |
| 11.6.1 | `Find field` | HTTP · GET | Uri `_api/web/lists(guid'@{LID}')/fields?$filter=InternalName eq '@{F?['name']}'&$select=Id` · H-get |
| 11.6.2 | `New field?` | Condition | `empty(body('Find_field')?['value'])` is `true` |
| 11.6.3 | *(Yes)* `Field body` | Compose | `if(empty(F?['lookupList']), F?['body'], json(replace(string(F?['body']), '__LOOKUP_LIST_ID__', variables('ListIds')?[F?['lookupList']])))` |
| 11.6.4 | *(Yes)* `Create field` | HTTP · POST | Uri `_api/web/lists(guid'@{LID}')/fields/createfieldasxml` · H-post · Body `outputs('Field_body')` |

Lookup columns point to lists created earlier in the loop. The JSON lists them in dependency order. `Licenses → RenewedBy` points to its own list, which already exists by then.

### 3.5 Views and column formatting

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 11.7 | `For each view` | Apply to each | `L?['views']`. Below, `V` = `items('For_each_view')` |
| 11.7.1 | `Find view` | HTTP · GET | Uri `_api/web/lists(guid'@{LID}')/views?$filter=Title eq '@{encodeUriComponent(V?['title'])}'&$select=Id` · H-get |
| 11.7.2 | `New view?` | Condition | `empty(body('Find_view')?['value'])` is `true` (existing views are left as they are) |
| 11.7.3 | *(Yes)* `Create view` | HTTP · POST | Uri `_api/web/lists(guid'@{LID}')/views` · H-post · Body `{"__metadata":{"type":"SP.View"},"Title":"@{V?['title']}","PersonalView":false,"ViewQuery":"@{V?['query']}"}` |
| 11.7.4 | *(Yes)* Set variable | `ViewId` | `body('Create_view')?['d']?['Id']` |
| 11.7.5 | *(Yes)* `View settings` | HTTP · MERGE | Uri `_api/web/lists(guid'@{LID}')/views(guid'@{variables('ViewId')}')` · H-merge · Body `{"__metadata":{"type":"SP.View"},"RowLimit":100,"Paged":true,"DefaultView":@{if(equals(V?['default'], true), 'true', 'false')}}` |
| 11.7.6 | *(Yes)* `Clear columns` | HTTP · POST | Uri `.../views(guid'@{variables('ViewId')}')/viewfields/removeallviewfields` · H-post |
| 11.7.7 | *(Yes)* `For each column` | Apply to each | `V?['fields']` → HTTP POST `.../views(guid'@{variables('ViewId')}')/viewfields/addviewfield('@{items('For_each_column')}')` · H-post |
| 11.8 | `For each formatter` | Apply to each | `L?['formatters']` |
| 11.8.1 | `Formatter body` | Compose | `setProperty(json('{"__metadata":{"type":"SP.Field"}}'), 'CustomFormatter', items('For_each_formatter')?['json'])` |
| 11.8.2 | `Set formatter` | HTTP · MERGE | Uri `_api/web/lists(guid'@{LID}')/fields/getbyinternalnameortitle('@{items('For_each_formatter')?['field']}')` · H-merge · Body `outputs('Formatter_body')` |

The view queries (CAML) contain only single quotes, so they are safe inside the JSON string in 11.7.3.

### 3.6 Config seed (after the list loop)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 12.1 | `Find key` | HTTP · GET | Uri `_api/web/lists(guid'@{variables('ListIds')?['Config']}')/items?$filter=Title eq '@{items('For_each_config')?['key']}'&$select=Id` · H-get |
| 12.2 | `New key?` | Condition | `empty(body('Find_key')?['value'])` is `true` (existing values are never overwritten) |
| 12.3 | *(Yes)* `Value` | Compose | `replace(replace(replace(items('For_each_config')?['value'], '{{SiteUrl}}', outputs('SiteUrl')), '{{EscalationDL}}', outputs('EscDL')), '{{TestRecipient}}', outputs('TestTo'))` |
| 12.4 | *(Yes)* `Config body` | Compose | `setProperty(setProperty(setProperty(json('{"__metadata":{"type":"SP.Data.ConfigListItem"}}'), 'Title', items('For_each_config')?['key']), 'ConfigValue', outputs('Value')), 'ConfigDescription', items('For_each_config')?['description'])` |
| 12.5 | *(Yes)* `Add key` | HTTP · POST | Uri `_api/web/lists(guid'@{variables('ListIds')?['Config']}')/items` · H-post · Body `outputs('Config_body')` |

**Run time and limits:** a first run makes about 650 action calls and takes 5–15 minutes. Microsoft 365 licenses allow 6,000 flow requests per user per 24 hours, so you can run it several times a day. A re-run skips everything that exists and makes about 300 calls.

## 4. Check after the run (G1)

Same checks as [`../README.md` §6](../README.md). In addition:

- [ ] Run history: every action is green. The `Done` output lists 9 or 10 list GUIDs
- [ ] Lists show their display names (`Licenses & Contracts`) and URLs (`/Lists/Licenses`)
- [ ] *Licenses & Contracts → Notice Deadline* shows dates (calculated column)
- [ ] Lookup columns (Owning SCBX Unit, Vendor, Technology, Related Application, Renewed By) offer values from the right lists
- [ ] `Config` has 12 keys, with `SiteUrl`, `EscalationDL` and `TestRecipient` filled in
- [ ] Run F0 a second time: it succeeds and creates nothing new

## 5. Manual steps (the script did these with PowerShell)

These need a few minutes in the browser, as a site owner.

| # | Step | How |
|---|---|---|
| P1 | **Permission level "Contribute without delete"** | Site → ⚙ → *Site permissions* → *Advanced permissions settings* → ribbon *Permission Levels* → open **Contribute** → bottom: *Copy Permission Level* → name `Contribute without delete` → untick **Delete Items** and **Delete Versions** → *Create* |
| P2 | **Grant the groups** | *Advanced permissions settings* → *Grant Permissions* → type the Entra group → *Show options* → untick *Send an email*, choose the level: `AppReg-Admins` = Full Control, `AppReg-Contributors` = Contribute without delete, `AppReg-Readers` = Read, `AppReg-Finance` = Read, service account = Contribute. Remove "Everyone except external users" if present |
| P3 | **Restricted lists**: `Config`, `Notification_Log`, `Registry Backups`, `License_Financials` | List → ⚙ *List settings* → *Permissions for this list* → *Stop Inheriting Permissions* → select all except **AppReg-Admins** and yourself → *Remove User Permissions*. Then *Grant Permissions*: service account **Contribute** (Read on `License_Financials`), `AppReg-Finance` **Contribute** on `License_Financials` only. Set AppReg-Admins to Read on `Notification_Log` and `Registry Backups` |
| P4 | **Time zone** | ⚙ → *Site information* → *View all site settings* → *Regional settings* → **(UTC+07:00) Bangkok, Hanoi, Jakarta** → OK. Do this **before** importing data |
| P5 | Calendar view, conditional form formulas, choice values, Teams tab | Same as the script route: [`../README.md` §5](../README.md) M4–M7 |
| P6 | Sensitivity label, external sharing | Site owner: ⚙ → *Site information* → Sensitivity. External sharing is set by a **SharePoint admin**. Ask them to set the site to *Only people in your organization* |

Do P1–P3 **after** the test-data import and flow tests if you want to keep testing as a single user. Before UAT, test with a Contributor and a Reader account (T7, T20).
