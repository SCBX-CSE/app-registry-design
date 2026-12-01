# 00 — Common setup and patterns (read first)

Every flow sheet (F0, F1, F2, F4–F8) uses the setup and patterns on this page. Design reference: v0.2 §7.

Conventions in the sheets:

- **Action names** are shown in `code`. Rename each action to exactly that name, because expressions refer to actions by name. Spaces become `_` in expressions, for example `Get items Config` → `body('Get_items_Config')`.
- **Expressions** are entered in the *Expression* tab of the dynamic content panel, without the leading `@`. When a sheet shows `@{...}`, the expression is embedded inside text.
- Inside tables, a pipe character is shown as `\|` because of Markdown. **Type a plain `|`** in Power Automate.
- Use the **classic designer** if the new designer hides a setting (Settings → toggle "New designer" off).

## 1. Site address and how flows move between tenants (AR-40)

Two ways to build and move the flows. **Route A is the default**, because it works in a Business Basic test tenant and in an environment without Dataverse.

### Route A: plain flows + legacy package export (default)

1. Build each flow under **My flows** (not in a solution).
2. Make the **first two actions** of every flow (after the trigger) two Composes. Every sheet's `SiteUrl` and `SiteRel` mean these Composes:

| Action | Type | Value |
|---|---|---|
| `SiteUrl` | Compose | `https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry` |
| `SiteRel` | Compose | `/sites/SCBX-AppRegistry` |

   In expressions, write them as `outputs('SiteUrl')` and `outputs('SiteRel')`. Where a sheet writes `@{SiteRel}`, type `@{outputs('SiteRel')}`.
3. In every SharePoint action, set **Site Address** with *Enter custom value* → `outputs('SiteUrl')`. Set **List Name** with *Enter custom value* → the list's display name (for example `Licenses & Contracts`). Column names then don't appear in dynamic content. That's expected, because the sheets use expressions such as `item()?['ExpiryDate']`.
4. **Moving to the SCBX tenant:** in the test tenant, go to *My flows* → flow → *Export* → **Package (.zip)**. In the SCBX tenant, go to *My flows* → *Import* → **Import package (Legacy)** → upload → for each connection, *Select during import* → choose or create your connection → *Import*. Then:
   - edit the two Composes to the SCBX site;
   - **F4a–F4d only:** re-select the site and list in the **trigger**, because triggers can't use the Compose;
   - **Excel actions (F8):** re-select Location, Library and File;
   - **Teams actions:** the Team and Channel come from Config, so nothing changes.
5. **Run as the service account:** import the packages while signed in as `svc-appregistry`, so it owns the flows and their connections. Then add a Registry Admin as **co-owner** (flow → *Share*). If the service account isn't ready yet, import under your own account and repeat the import later as the service account.

### Route B: solution with environment variables (when the environment has Dataverse)

Create a solution `SCBX App Registry` (publisher `CCoE`, prefix `appreg`). Add the Text environment variables `appreg_SiteUrl` and `appreg_SiteRelUrl`, and create the flows inside it. Use the environment variables wherever this pack says `SiteUrl` and `SiteRel`. Export and import the solution as a whole, and switch connection references to the service account in the target. Solutions can move across tenants, but the target environment must have Dataverse.

## 2. Flow skeleton (every scheduled flow)

```
Trigger
Initialize variable ...            (all variables are initialized here, at top level)
Scope  Try
    ... all steps ...
Scope  Catch        ← Configure run after: Try "has failed" and "has timed out"
    Post message in a chat or channel  (Flow bot → Channel → AlertsTeamId / AlertsChannelId)
        Message:  ⚠ <flow name> failed. Run: @{outputs('Run_URL')}
```

`Run_URL` (a Compose inside Catch):

```
concat('https://make.powerautomate.com/environments/', workflow()?['tags']?['environmentName'],
       '/flows/', workflow()?['name'], '/runs/', workflow()?['run']?['name'])
```

Flow settings: keep **Apply to each** sequential (concurrency off), because the loops use variables.

## 3. Read Config into one object

| Action | Type | Settings |
|---|---|---|
| `Get items Config` | SharePoint · Get items | List `Config`, Top Count `500` |
| `Select Config` | Data Operation · Select | From `body('Get_items_Config')?['value']`. Switch Map to **text mode**, value below |
| `Config` | Compose | `json(concat('{', join(body('Select_Config'), ','), '}'))` |

`Select Config` map, in text mode:

```
concat('"', item()?['Title'], '":"',
  replace(replace(replace(replace(coalesce(item()?['ConfigValue'], ''), '\', '\\'), '"', '\"'),
  decodeUriComponent('%0A'), ' '), decodeUriComponent('%0D'), ''), '"')
```

Use values as `outputs('Config')?['NotifyMode']`. All values are strings, so wrap numbers in `int()`.

## 4. Dates in Bangkok time (important)

SharePoint stores date-only values as midnight **Bangkok** time converted to UTC. Power Automate returns them in UTC: *31 Dec 2026* comes back as `2026-12-30T17:00:00Z`. Always convert to the local date first, or day counts will be one day short.

| Need | Expression |
|---|---|
| `Today` (Compose) | `formatDateTime(convertFromUtc(utcNow(), 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| Local date of a SharePoint date | `formatDateTime(convertFromUtc(<date>, 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| Days from today to a local date | `div(sub(ticks(<localDate>), ticks(outputs('Today'))), 864000000000)` |
| `Monday` of this week (Compose) | `formatDateTime(addDays(outputs('Today'), mul(-1, mod(add(dayOfWeek(outputs('Today')), 6), 7))), 'yyyy-MM-dd')` |
| `IsMonday` (Compose) | `equals(dayOfWeek(outputs('Today')), 1)` |
| Value to **write** to a date-only column | `concat(<yyyy-MM-dd>, 'T12:00:00Z')`. Noon UTC is the same calendar day in Bangkok |

Comparing `yyyy-MM-dd` strings with `less()` and `greater()` works, because the strings sort in date order.

## 5. Update only the changed columns (HTTP MERGE)

The SharePoint **Update item** action needs every required column, and it rewrites them. To change only one or two columns (design principle 6), use **Send an HTTP request to SharePoint**:

| Setting | Value |
|---|---|
| Site Address | `SiteUrl` |
| Method | `POST` |
| Uri | `_api/web/GetList('@{SiteRel}/Lists/<ListUrl>')/items(@{<item ID>})` |
| Headers | `Accept: application/json;odata=verbose` · `Content-Type: application/json;odata=verbose` · `IF-MATCH: *` · `X-HTTP-Method: MERGE` |
| Body | `{ "__metadata": { "type": "<EntityType>" }, "<Column>": <value>, ... }` |

| List | `<ListUrl>` | `<EntityType>` |
|---|---|---|
| Applications | `Applications` | `SP.Data.ApplicationsListItem` |
| Technology | `Technology` | `SP.Data.TechnologyListItem` |
| Licenses & Contracts | `Licenses` | `SP.Data.LicensesListItem` |
| App-Technology Map | `AppTechMap` | `SP.Data.AppTechMapListItem` |
| Config | `Config` | `SP.Data.ConfigListItem` |

To verify an entity type name, open this URL in the browser: `<SiteUrl>/_api/web/GetList('<SiteRel>/Lists/Licenses')?$select=ListItemEntityTypeFullName`

Values to send:

- choice and text: `"≤30"`;
- number: `85`;
- Yes/No: `true`;
- date: `"2027-11-29T12:00:00Z"`.

The update is made by the connection account (the service account), which the F4 trigger condition ignores.

## 6. Recipients and test mode

All flows respect `Config.NotifyMode`. Add these Composes before each email:

| Compose | Expression |
|---|---|
| `Is_Live` | `equals(outputs('Config')?['NotifyMode'], 'Live')` |
| `Mail_To` | `if(outputs('Is_Live'), <real To>, outputs('Config')?['TestRecipient'])` |
| `Mail_CC` | `if(outputs('Is_Live'), <real CC>, '')` |
| `Mail_Prefix` | `if(outputs('Is_Live'), '', '[TEST] ')` |

In test mode, add this line to the top of the email body: `Intended To: <real To> · CC: <real CC>`.

Email action: **Office 365 Outlook · Send an email (V2)**, sent from the connection account. Use `;` between addresses.

## 7. Notification log (de-duplication)

| Action | Type | Settings |
|---|---|---|
| `Get log` | SharePoint · Get items | List `Notification_Log`, Filter Query `LogKey eq '@{<key>}'`, Top Count `1` |
| Test | Expression | `empty(body('Get_log')?['value'])`, true means not sent yet |
| `Create log` | SharePoint · Create item | Summary = subject · Log Key = key · Item ID · Item Type · Threshold · Recipients = `concat(To, ' \| CC ', CC)` · Sent On = `utcNow()` · Flow Run ID = `workflow()?['run']?['name']` |

Log keys:

| Case | Key |
|---|---|
| License threshold | `LIC-027\|90`, `LIC-027\|NOTICE`, `LIC-027\|EXPIRED` |
| Weekly expired repeat | `LIC-027\|EXPIRED\|W2027-01-04` (the Monday of the week) |
| Review reminder | `APP-001\|REVIEW\|W2027-01-04` |
| End-of-support notice | `EOS\|owner@scbx.com\|2027-01` |

## 8. Teams posts

**Microsoft Teams · Post card in a chat or channel** (or *Post message* for HTML):

- Post as **Flow bot**
- Post in **Channel**
- Team = custom value `outputs('Config')?['AlertsTeamId']`
- Channel = custom value `outputs('Config')?['AlertsChannelId']`

The connection account must be a member of that team (O2).

## 9. Item links

```
concat(outputs('Config')?['SiteUrl'], '/Lists/Licenses/DispForm.aspx?ID=', <ID>)
concat(outputs('Config')?['SiteUrl'], '/Lists/Applications/EditForm.aspx?ID=', <ID>)
```

## 10. Daily request limit (Microsoft 365 licenses)

Flows owned by a user with a Microsoft 365 license (E3, E5, Business Basic) can make about **6,000 Power Platform requests per 24 hours**. **Every action run counts**, including Compose, Condition, loops, retries and pagination. The flows are designed to stay below this:

| Flow | Typical daily actions |
|---|---|
| F1 | 150–1,500. Only licenses that need evaluation enter the loop (F1 step B12a) |
| F4a–d | about 15 per edited item |
| F2, F5, F6, F7 | weekly or monthly, a few hundred each |
| F0, F8 | one-off. Run F8 per sheet, and Licenses in batches of about 200 |

If the service account approaches the limit, flows slow down (throttling) rather than fail. To check usage, go to the Power Platform admin center → *Analytics* → *Power Automate* → usage, or ask the M365 admin. If it becomes a problem, a **Power Automate Process** license on the service account removes the concern.
