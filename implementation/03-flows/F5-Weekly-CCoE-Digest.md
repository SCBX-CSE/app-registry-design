# F5 — Weekly CCoE Digest

Design v0.2 §7.5 · Breakdown AR-45

## Behaviour

Every Monday at 09:30, the flow posts one message to the CCoE Registry Alerts channel with seven sections:

- licenses expiring in 30 days and in 31–90 days;
- notice deadlines in the next 60 days;
- expired items;
- reviews overdue (more than 30 days in bold);
- records below 80% completeness;
- technology reaching end of support within 180 days;
- owner issues.

The digest goes to the internal CCoE channel, so `NotifyMode` doesn't change its recipients. It shows `[TEST]` in the title while in test mode.

## Trigger

**Recurrence**: weekly, Monday, `9`:`30`, *(UTC+07:00) Bangkok*.

## Steps (inside `Scope Try`)

### 1. Load

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1.1 | Config, `Today`, `Is_Live` | — | Common §3, §4, §6 |
| 1.2 | `D30`, `D60`, `D90`, `D180` | Compose ×4 | `formatDateTime(addDays(outputs('Today'), 30), 'yyyy-MM-dd')` (and 60, 90, 180) |
| 1.3 | `Get items Licenses` | Get items | Same filter as F1 B9 |
| 1.4 | `Get items Apps` | Get items | `Applications`, Filter `Lifecycle ne 'Retired'`, Top 5000 |
| 1.5 | `Get items Tech` | Get items | `Technology`, Top 5000 |

### 2. Shape (Select, map in **key/value** mode)

| # | Action | From | Keys → values |
|---|---|---|---|
| 2.1 | `Lic` | `body('Get_items_Licenses')?['value']` | `ID` → `item()?['ID']`; `Label` → `concat(item()?['LicenseID'], ' ', item()?['Title'], ' (', item()?['RenewalOwner']?['DisplayName'], ')')`; `Expiry` → `formatDateTime(convertFromUtc(item()?['ExpiryDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd')`; `Notice` → `formatDateTime(addDays(convertFromUtc(item()?['ExpiryDate'], 'SE Asia Standard Time'), mul(-1, int(coalesce(item()?['NoticePeriodDays'], 0)))), 'yyyy-MM-dd')` |
| 2.2 | `App` | `body('Get_items_Apps')?['value']` | `Label` → `concat(item()?['AppID'], ' ', item()?['Title'])`; `Next` → `if(empty(coalesce(item()?['NextReviewDate'], '')), '', formatDateTime(convertFromUtc(item()?['NextReviewDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd'))`; `Pct` → `coalesce(item()?['Completeness'], 0)`; `Issue` → `coalesce(item()?['OwnerIssue'], false)`; `Note` → `coalesce(item()?['OwnerIssueNote'], '')` |
| 2.3 | `Tech` | `body('Get_items_Tech')?['value']` | `Label` → `concat(item()?['TechID'], ' ', item()?['Title'], ' ', coalesce(item()?['Version'], ''), ' (', item()?['TechOwner']?['DisplayName'], ')')`; `EoS` → `if(empty(coalesce(item()?['EndOfSupportDate'], '')), '', formatDateTime(convertFromUtc(item()?['EndOfSupportDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd'))` |

### 3. Filter (advanced mode)

| # | Action | From | Condition |
|---|---|---|---|
| 3.1 | `Exp30` | `body('Lic')` | `@and(greaterOrEquals(item()?['Expiry'], outputs('Today')), lessOrEquals(item()?['Expiry'], outputs('D30')))` |
| 3.2 | `Exp90` | `body('Lic')` | `@and(greater(item()?['Expiry'], outputs('D30')), lessOrEquals(item()?['Expiry'], outputs('D90')))` |
| 3.3 | `Expired` | `body('Lic')` | `@less(item()?['Expiry'], outputs('Today'))` |
| 3.4 | `Notice60` | `body('Lic')` | `@and(greaterOrEquals(item()?['Notice'], outputs('Today')), lessOrEquals(item()?['Notice'], outputs('D60')), less(item()?['Notice'], item()?['Expiry']))` |
| 3.5 | `Overdue` | `body('App')` | `@and(not(empty(item()?['Next'])), less(item()?['Next'], outputs('Today')))` |
| 3.6 | `LowPct` | `body('App')` | `@less(float(item()?['Pct']), 80)` |
| 3.7 | `Issues` | `body('App')` | `@equals(item()?['Issue'], true)` |
| 3.8 | `EoS180` | `body('Tech')` | `@and(not(empty(item()?['EoS'])), lessOrEquals(item()?['EoS'], outputs('D180')))` |

### 4. Render each list (Select, **text mode**) and post

| # | Action | From | Map |
|---|---|---|---|
| 4.1 | `R_Exp30` | `body('Exp30')` | `concat('• ', item()?['Label'], ' — expires ', item()?['Expiry'])` |
| 4.2 | `R_Exp90` | `body('Exp90')` | same as 4.1 |
| 4.3 | `R_Expired` | `body('Expired')` | `concat('• ', item()?['Label'], ' — expired ', item()?['Expiry'])` |
| 4.4 | `R_Notice60` | `body('Notice60')` | `concat('• ', item()?['Label'], ' — notice deadline ', item()?['Notice'])` |
| 4.5 | `R_Overdue` | `body('Overdue')` | `if(less(item()?['Next'], formatDateTime(addDays(outputs('Today'), -30), 'yyyy-MM-dd')), concat('• <b>', item()?['Label'], ' — due ', item()?['Next'], '</b>'), concat('• ', item()?['Label'], ' — due ', item()?['Next']))` |
| 4.6 | `R_LowPct` | `body('LowPct')` | `concat('• ', item()?['Label'], ' — ', string(item()?['Pct']), '%')` |
| 4.7 | `R_Issues` | `body('Issues')` | `concat('• ', item()?['Label'], ' — ', item()?['Note'])` |
| 4.8 | `R_EoS` | `body('EoS180')` | `concat('• ', item()?['Label'], ' — end of support ', item()?['EoS'])` |
| 4.9 | `Section` (helper, repeat inline) | — | for each list: `concat('<p><b>', <title>, ' (', string(length(body('<Filter>'))), ')</b><br>', if(empty(body('<R_x>')), 'None', join(body('<R_x>'), '<br>')), '</p>')` |
| 4.10 | `Digest` | Compose | `concat('<h3>', if(outputs('Is_Live'), '', '[TEST] '), 'SCBX App Registry — weekly digest ', outputs('Today'), '</h3>', <section Exp30 "Expiring in 30 days">, <section Exp90 "Expiring in 31–90 days">, <section Notice60 "Notice deadlines in 60 days">, <section Expired "Expired, not renewed">, <section Overdue "Reviews overdue (bold = more than 30 days)">, <section LowPct "Completeness below 80%">, <section EoS180 "End of support within 180 days">, <section Issues "Owner issues">)` |
| 4.11 | `Post digest` | Teams · Post message in a chat or channel | Flow bot → Channel (Common §8) · Message `outputs('Digest')` |

The `Digest` compose is long. Build one Compose per section (`S1`…`S8`) using the 4.9 pattern, then `concat()` them in 4.10.

## Tests

- The counts in each section match the corresponding list views on the same day (Expiring within 90 days = Exp30 + Exp90, Notice deadline within 60 days, Expired, Review Overdue, Owner Issue).
- With the test data: Exp30 contains LIC-903 and LIC-908. Exp90 contains LIC-901, LIC-902, LIC-907, and LIC-909. Expired contains LIC-905. Notice60 contains LIC-906 and others whose notice deadline falls within 60 days. Overdue contains APP-904. EoS180 contains TEC-901 and TEC-902.
