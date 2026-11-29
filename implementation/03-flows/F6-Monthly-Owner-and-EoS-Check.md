# F6 — Monthly Owner Check & End-of-Support Notice

Design v0.2 §7.6, §12.3 · Breakdown AR-46 · Test T18

## Behaviour

On the first Monday of each month, the flow runs two parts:

- **Owner check.** It checks every person who owns an application or technology record in Entra ID. Owners who are **not found** or **disabled** are flagged with `OwnerIssue = Yes` (and a note on applications). Flags are cleared when the owner becomes valid again. Only records whose flag changes are written. Each affected Unit Head gets one email listing their applications.
- **End-of-support notice.** Each `TechOwner` gets one email listing their technology items with end of support within 180 days. Items within 90 days are marked **urgent**, and the email lists the impacted applications.

## Trigger

**Recurrence**: weekly, Monday, `10`:`00`, Bangkok. The first step stops the run unless it's the first Monday of the month.

## Variables (top level)

| Variable | Type | Initial |
|---|---|---|
| `Invalid` | Array | `[]` |
| `Rows` | String | `''` |

## Steps (inside `Scope Try`)

### 1. Gate and load

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1.1 | Config, `Today`, `Is_Live` | — | Common §3, §4, §6 |
| 1.2 | `First Monday?` | Condition | `lessOrEquals(int(formatDateTime(outputs('Today'), 'dd')), 7)` is `false` → **Terminate** (Succeeded) |
| 1.3 | `Get items Apps` | Get items | `Applications`, Filter `Lifecycle ne 'Retired'`, Top 5000 |
| 1.4 | `Get items Tech` | Get items | `Technology`, Top 5000 |
| 1.5 | `Get items Map`, `Get items Units` | Get items | `App-Technology Map`, `Ref_Units` |

### 2. Distinct owner emails (people only; groups are skipped)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 2.1 | `Sel BO` | Select (text) | From apps · `toLower(coalesce(item()?['BusinessOwner']?['Email'], ''))` |
| 2.2 | `Sel TO` | Select (text) | From apps · `toLower(coalesce(item()?['TechnicalOwner']?['Email'], ''))` |
| 2.3 | `Tech people` | Filter array | From tech · `@startsWith(coalesce(item()?['TechOwner']?['Claims'], ''), 'i:0#.f\|membership\|')` |
| 2.4 | `Sel TechO` | Select (text) | From `body('Tech_people')` · `toLower(coalesce(item()?['TechOwner']?['Email'], ''))` |
| 2.5 | `AllEmails` | Filter array | From `union(body('Sel_BO'), body('Sel_TO'), body('Sel_TechO'))` · `@not(empty(item()))` |

### 3. Check each owner in Entra ID

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 3.1 | `For each email` | Apply to each | `body('AllEmails')` |
| 3.2 | `Find user` | Office 365 Users · **Search for users (V2)** | Search term `items('For_each_email')` · Top `1` |
| 3.3 | `Bad?` | Compose | `or(empty(body('Find_user')?['value']), equals(first(body('Find_user')?['value'])?['AccountEnabled'], false))` |
| 3.4 | `If bad` | Condition | `outputs('Bad?')` is `true` → **Append to array variable** `Invalid` = `items('For_each_email')` |

> *Search for users* returns an empty list for an unknown email instead of failing, so the run doesn't show false failures. Check on the test site (T18) that a **disabled** test account is returned with `AccountEnabled = false`. If your tenant hides disabled accounts from search, they show as "not found", which is also flagged. The outcome is the same.

### 4. Update flags (write only on change)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 4.1 | `App status` | Select (key/value) | From apps · `ID` → `item()?['ID']`; `Label` → `concat(item()?['AppID'], ' ', item()?['Title'])`; `UnitId` → `item()?['OwningUnit']?['Id']`; `Issue` → `or(contains(variables('Invalid'), toLower(coalesce(item()?['BusinessOwner']?['Email'], '-'))), contains(variables('Invalid'), toLower(coalesce(item()?['TechnicalOwner']?['Email'], '-'))))`; `Note` → `trim(concat(if(contains(variables('Invalid'), toLower(coalesce(item()?['BusinessOwner']?['Email'], '-'))), concat('BusinessOwner invalid (', item()?['BusinessOwner']?['Email'], ') '), ''), if(contains(variables('Invalid'), toLower(coalesce(item()?['TechnicalOwner']?['Email'], '-'))), concat('TechnicalOwner invalid (', item()?['TechnicalOwner']?['Email'], ')'), '')))`; `WasIssue` → `coalesce(item()?['OwnerIssue'], false)`; `WasNote` → `coalesce(item()?['OwnerIssueNote'], '')` |
| 4.2 | `App changed` | Filter array | From `body('App_status')` · `@or(not(equals(item()?['Issue'], item()?['WasIssue'])), not(equals(item()?['Note'], item()?['WasNote'])))` |
| 4.3 | `For each changed app` | Apply to each | MERGE (Common §5) `.../Lists/Applications')/items(@{items('For_each_changed_app')?['ID']})` · Body `{"__metadata":{"type":"SP.Data.ApplicationsListItem"},"OwnerIssue":@{items('For_each_changed_app')?['Issue']},"OwnerIssueNote":"@{items('For_each_changed_app')?['Note']}"}` |
| 4.4 | `Tech status` / `Tech changed` / loop | Select, Filter, Apply to each | Same pattern for Technology with `Issue` → `and(startsWith(coalesce(item()?['TechOwner']?['Claims'], ''), 'i:0#.f\|membership\|'), contains(variables('Invalid'), toLower(coalesce(item()?['TechOwner']?['Email'], '-'))))`. MERGE `OwnerIssue` only (`SP.Data.TechnologyListItem`) |

In the 4.3 body, the boolean is written **without quotes**: `"OwnerIssue":true`.

### 5. Notify Unit Heads (one email per unit)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 5.1 | `App issues` | Filter array | From `body('App_status')` · `@equals(item()?['Issue'], true)` |
| 5.2 | `Unit ids` | Select (text) | From `body('App_issues')` · `item()?['UnitId']` |
| 5.3 | `For each unit` | Apply to each | `union(body('Unit_ids'), body('Unit_ids'))` |
| 5.4 | `Unit apps` | Filter array | From `body('App_issues')` · `@equals(item()?['UnitId'], items('For_each_unit'))` |
| 5.5 | `Unit` | Filter array | From units · `@equals(item()?['ID'], items('For_each_unit'))` |
| 5.6 | `Unit lines` | Select (text) | From `body('Unit_apps')` · `concat('• ', item()?['Label'], ' — ', item()?['Note'])` |
| 5.7 | `Real_To` | Compose | `coalesce(first(body('Unit'))?['UnitHead']?['Email'], outputs('Config')?['EscalationDL'])` |
| 5.8 | `Send email` | Send an email (V2) | To per Common §6 · Subject `@{outputs('Mail_Prefix')}[SCBX App Registry] Application owners to reassign — @{first(body('Unit'))?['Title']}` · Body: `The owners below are no longer active in Entra ID. Please reassign them in the registry within 2 weeks.<br>@{join(body('Unit_lines'), '<br>')}<br><a href="@{outputs('Config')?['SiteUrl']}/Lists/Applications">Open Applications (view: Owner Issue)</a>` |

### 6. End-of-support notice to Tech Owners

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 6.1 | `D90`, `D180` | Compose | `formatDateTime(addDays(outputs('Today'), 90), 'yyyy-MM-dd')`, same for 180 |
| 6.2 | `EoS items` | Filter array | From tech · `@and(not(empty(coalesce(item()?['EndOfSupportDate'], ''))), lessOrEquals(formatDateTime(convertFromUtc(item()?['EndOfSupportDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd'), outputs('D180')))` |
| 6.3 | `EoS owners` | Select (text) | From `body('EoS_items')` · `coalesce(item()?['TechOwner']?['Email'], '')` |
| 6.4 | `For each owner` | Apply to each | From a Filter array over `union(body('EoS_owners'), body('EoS_owners'))` with `@not(empty(item()))` |
| 6.5 | `Key` | Compose | `concat('EOS\|', toLower(items('For_each_owner')), '\|', formatDateTime(outputs('Today'), 'yyyy-MM'))` |
| 6.6 | `Get log` / `Not sent?` | Get items, Condition | Common §7 |
| 6.7 | `Set Rows` | Set variable | `Rows` = `''` |
| 6.8 | `Owner items` | Filter array | From `body('EoS_items')` · `@equals(item()?['TechOwner']?['Email'], items('For_each_owner'))` |
| 6.9 | `For each item` | Apply to each | `body('Owner_items')` |
| 6.9.1 | `EoS_local` | Compose | `formatDateTime(convertFromUtc(items('For_each_item')?['EndOfSupportDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| 6.9.2 | `Item map` | Filter array | From map · `@equals(item()?['Technology']?['Id'], items('For_each_item')?['ID'])` |
| 6.9.3 | `Item apps` | Select (text) | From `body('Item_map')` · `item()?['Application']?['Value']` |
| 6.9.4 | `Append Rows` | Append to string variable | `concat('<tr><td>', if(lessOrEquals(outputs('EoS_local'), outputs('D90')), '<b style="color:#a00">URGENT</b> ', ''), items('For_each_item')?['TechID'], ' ', items('For_each_item')?['Title'], ' ', coalesce(items('For_each_item')?['Version'], ''), '</td><td>', outputs('EoS_local'), '</td><td>', if(empty(body('Item_apps')), '-', join(body('Item_apps'), ', ')), '</td></tr>')` |
| 6.10 | `Send email` | Send an email (V2) | To `items('For_each_owner')` (Common §6) · Subject `@{outputs('Mail_Prefix')}[SCBX App Registry] Technology reaching end of support` · Body `<table border="1" cellpadding="4" style="border-collapse:collapse"><tr><th>Technology</th><th>End of support</th><th>Applications</th></tr>@{variables('Rows')}</table><p>Plan upgrades or replacements and update the registry.</p>` |
| 6.11 | `Create log` | Create item | Key `outputs('Key')`, Item Type `Technology`, Threshold `EOS-180` |

## Tests

| Test | Expected |
|---|---|
| T18 (APP-905, `{DISABLED_USER}` as Technical Owner) | APP-905 `OwnerIssue = Yes`, note "TechnicalOwner invalid (...)"; Unit Head of *CCoE (Test)* emailed; second run makes no change |
| Clear | Change APP-905's Technical Owner to an active user; next run clears the flag |
| EoS | `{OWNER2}` gets TEC-902 marked URGENT (80 days); `{OWNER1}` gets TEC-901 (150 days) with APP-904 and APP-905 |
