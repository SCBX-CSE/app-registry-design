# 00 — Common setup and patterns (read first)

Every flow sheet (F1, F2, F4–F7) uses the setup and patterns on this page. Design reference: v0.2 §7.

Conventions in the sheets:

- **Action names** are shown in `code`. Rename each action to exactly that name, because expressions refer to actions by name. Spaces become `_` in expressions, for example `Get items Config` → `body('Get_items_Config')`.
- **Expressions** are entered in the *Expression* tab of the dynamic content panel, without the leading `@`. When a sheet shows `@{...}`, the expression is embedded inside text.
- Inside tables, a pipe character is shown as `\|` because of Markdown. **Type a plain `|`** in Power Automate.
- Use the **classic designer** if the new designer hides a setting (Settings → toggle "New designer" off).

## 1. Solution, environment variables, connection references (AR-40)

1. Go to make.powerautomate.com → *Solutions* → **New solution**. Name `SCBX App Registry`, publisher `CCoE` (prefix `appreg`).
2. In the solution, add **environment variables** (*New → More → Environment variable*, data type *Text*):

| Display name | Name | Example value |
|---|---|---|
| Registry Site URL | `appreg_SiteUrl` | `https://<tenant>.sharepoint.com/sites/SCBX-AppRegistry` |
| Registry Site Relative URL | `appreg_SiteRelUrl` | `/sites/SCBX-AppRegistry` |

   In flows they appear in dynamic content under *Environment variables*. In expressions, write them as `parameters('Registry Site URL (appreg_SiteUrl)')`. The sheets abbreviate these to **`SiteUrl`** and **`SiteRel`**.

3. Create every flow **inside the solution** (*New → Automation → Cloud flow*). This creates **connection references** for SharePoint, Office 365 Outlook, Microsoft Teams, and Office 365 Users.
   - Build with your own account first.
   - When the service account is ready (O2): *Solution → Connection references → edit each* → pick a connection signed in as `svc-appregistry`. Then add the service account as a flow **co-owner**. Nothing needs to be rebuilt.
4. Use the environment variable for **Site Address** in every SharePoint action (*Enter custom value → SiteUrl*). Use list names as they appear in the drop-down.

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
