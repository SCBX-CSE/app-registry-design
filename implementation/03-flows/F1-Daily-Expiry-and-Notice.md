# F1 — Daily Expiry & Notice Evaluation

Design v0.2 §7.1 · Breakdown AR-41, AR-42 · Tests T1–T5, T10–T13, T19

## Behaviour summary

For each open license (status not Renewed or Will Not Renew), the flow does the following:

1. Calculates **Days** to expiry and **DaysToNotice** in Bangkok time.
2. Works out the **band** (`Healthy`, `≤90`, `≤60`, `≤30`, `≤7`, `Expired`) and the new **status**: Renewal Planning at the first alert, or Expired once past expiry.
3. Writes `ExpiryBand` and `RenewalStatus` **only if either changed**.
4. Works out which notifications are due, at most two:
   - **Threshold**: the *lowest* threshold that Days is at or below (90/60/30/7), or `EXPIRED`. Higher thresholds that were missed are not sent (T19).
   - **NOTICE**: only when `NoticePeriodDays + NoticeBufferDays > max threshold (90)`, and the notice deadline is 0–30 days away.
5. For each due notification that is not already in `Notification_Log`, it sends the email (and a Teams post for 30, 7 and EXPIRED), then writes the log. An expired item repeats only on Mondays, with a weekly key.

## Trigger and settings

| Setting | Value |
|---|---|
| Trigger | **Recurrence**: Interval 1, Frequency Day, Time zone *(UTC+07:00) Bangkok, Hanoi, Jakarta*, At these hours `8`, At these minutes `0` |
| Name | `F1 Daily Expiry and Notice` |

## Steps

### A. Top level (before `Try`)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| A1 | Recurrence | Trigger | as above |

### B. Inside `Scope Try`

| # | Action | Type | Settings / expression |
|---|---|---|---|
| B1 | `Get items Config`, `Select Config`, `Config` | — | Common pattern §3 |
| B2 | `Today` | Compose | `formatDateTime(convertFromUtc(utcNow(), 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| B3 | `Monday` | Compose | `formatDateTime(addDays(outputs('Today'), mul(-1, mod(add(dayOfWeek(outputs('Today')), 6), 7))), 'yyyy-MM-dd')` |
| B4 | `IsMonday` | Compose | `equals(dayOfWeek(outputs('Today')), 1)` |
| B5 | `Is_Live` | Compose | `equals(outputs('Config')?['NotifyMode'], 'Live')` |
| B6 | `Select Thresholds` | Select | From `split(outputs('Config')?['ExpiryThresholds'], ',')` · Map (**text mode**) `int(trim(item()))` |
| B7 | `MaxThreshold` | Compose | `max(body('Select_Thresholds'))` |
| B8 | `NoticeBuffer` | Compose | `int(outputs('Config')?['NoticeBufferDays'])` |
| B9 | `Get items Licenses` | SharePoint · Get items | List `Licenses & Contracts` · Filter Query `RenewalStatus ne 'Renewed' and RenewalStatus ne 'Will Not Renew'` · Top Count `5000` · Settings → **Pagination On, threshold 5000** |
| B10 | `Get items Map` | SharePoint · Get items | List `App-Technology Map` · Top Count `5000` · Pagination On 5000 |
| B11 | `Get items Apps` | SharePoint · Get items | List `Applications` · Filter Query `Lifecycle ne 'Retired'` · Top Count `5000` · Pagination On 5000 |
| B12a | `Needs evaluation` | Filter array | From `body('Get_items_Licenses')?['value']` · `@or(lessOrEquals(formatDateTime(convertFromUtc(item()?['ExpiryDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd'), formatDateTime(addDays(outputs('Today'), max(outputs('MaxThreshold'), add(int(coalesce(item()?['NoticePeriodDays'], 0)), outputs('NoticeBuffer')))), 'yyyy-MM-dd')), not(equals(coalesce(item()?['ExpiryBand']?['Value'], 'Healthy'), 'Healthy')))`. This keeps only licenses inside the alert window, or whose stored band isn't Healthy (so a band is reset after an expiry date is moved). One action instead of ~25 per healthy license, which keeps F1 inside the daily request limit (Common §10) |
| B12 | `For each license` | Apply to each | `body('Needs_evaluation')` (concurrency **off**) |

In the expressions below, **`L`** is short for `items('For_each_license')`. Type the full form.

### C. Inside `For each license`: evaluate

| # | Action | Type | Expression |
|---|---|---|---|
| C1 | `Expiry_local` | Compose | `formatDateTime(convertFromUtc(L?['ExpiryDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| C2 | `Days` | Compose | `div(sub(ticks(outputs('Expiry_local')), ticks(outputs('Today'))), 864000000000)` |
| C3 | `NoticeDays` | Compose | `int(coalesce(L?['NoticePeriodDays'], 0))` |
| C4 | `Notice_local` | Compose | `formatDateTime(addDays(outputs('Expiry_local'), mul(-1, outputs('NoticeDays'))), 'yyyy-MM-dd')` |
| C5 | `DaysToNotice` | Compose | `div(sub(ticks(outputs('Notice_local')), ticks(outputs('Today'))), 864000000000)` |
| C6 | `Filter due` | Filter array | From `body('Select_Thresholds')` · Advanced: `@greaterOrEquals(item(), outputs('Days'))` |
| C7 | `Lowest` | Compose | `if(or(less(outputs('Days'), 0), empty(body('Filter_due'))), null, min(body('Filter_due')))` |
| C8 | `Band` | Compose | `if(less(outputs('Days'), 0), 'Expired', if(equals(outputs('Lowest'), null), 'Healthy', concat('≤', string(outputs('Lowest')))))` |
| C9 | `NoticeDue` | Compose | `and(greater(add(outputs('NoticeDays'), outputs('NoticeBuffer')), outputs('MaxThreshold')), lessOrEquals(outputs('DaysToNotice'), outputs('NoticeBuffer')), greaterOrEquals(outputs('DaysToNotice'), 0))` |
| C10 | `Status` | Compose | `L?['RenewalStatus']?['Value']` |
| C11 | `NewStatus` | Compose | `if(and(less(outputs('Days'), 0), contains(createArray('Active', 'Renewal Planning', 'Renewal In Progress'), outputs('Status'))), 'Expired', if(and(equals(outputs('Status'), 'Active'), or(not(equals(outputs('Lowest'), null)), outputs('NoticeDue'))), 'Renewal Planning', outputs('Status')))` |
| C12 | `CurrentBand` | Compose | `coalesce(L?['ExpiryBand']?['Value'], '')` |

### D. Inside the loop: write only on change

| # | Action | Type | Settings |
|---|---|---|---|
| D1 | `Changed?` | Condition | `or(not(equals(outputs('Band'), outputs('CurrentBand'))), not(equals(outputs('NewStatus'), outputs('Status'))))` is equal to `true` |
| D2 | *(Yes)* `MERGE license` | Send an HTTP request to SharePoint | Common pattern §5. Uri `_api/web/GetList('@{SiteRel}/Lists/Licenses')/items(@{L?['ID']})` · Body below |

D2 body:

```json
{ "__metadata": { "type": "SP.Data.LicensesListItem" },
  "ExpiryBand": "@{outputs('Band')}",
  "RenewalStatus": "@{outputs('NewStatus')}" }
```

### E. Inside the loop: impacted applications

Run these for every license. They work in memory, so they're cheap.

| # | Action | Type | Settings / expression |
|---|---|---|---|
| E1 | `Filter map` | Filter array | From `body('Get_items_Map')?['value']` · `@equals(item()?['Technology']?['Id'], L?['Technology']?['Id'])` |
| E2 | `Select map app ids` | Select | From `body('Filter_map')` · Map (text) `item()?['Application']?['Id']` |
| E3 | `Select related ids` | Select | From `coalesce(L?['RelatedApplication'], json('[]'))` · Map (text) `item()?['Id']` |
| E4 | `AppIds` | Compose | `union(body('Select_map_app_ids'), body('Select_related_ids'))` |
| E5 | `Filter apps` | Filter array | From `body('Get_items_Apps')?['value']` · `@contains(outputs('AppIds'), item()?['ID'])` |
| E6 | `Select app labels` | Select | From `body('Filter_apps')` · Map (text) `if(equals(item()?['Criticality']?['Value'], 'Critical'), concat('<b>', item()?['AppID'], ' ', item()?['Title'], ' (Critical)</b>'), concat(item()?['AppID'], ' ', item()?['Title']))` |
| E7 | `Select tech owners` | Select | From `body('Filter_apps')` · Map (text) `item()?['TechnicalOwner']?['Email']` |
| E8 | `AppsHtml` | Compose | `if(empty(body('Filter_apps')), 'None mapped', join(body('Select_app_labels'), ', '))` |
| E9 | `TechOwnersCC` | Compose | `join(union(body('Select_tech_owners'), body('Select_tech_owners')), ';')` |

### F. Inside the loop: which notifications are due

| # | Action | Type | Expression |
|---|---|---|---|
| F1 | `ThresholdKey` | Compose | `if(less(outputs('Days'), 0), 'EXPIRED', if(equals(outputs('Lowest'), null), '', string(outputs('Lowest'))))` |
| F2 | `Candidates` | Compose | `createArray(if(outputs('NoticeDue'), 'NOTICE', ''), outputs('ThresholdKey'))` |
| F3 | `Filter candidates` | Filter array | From `outputs('Candidates')` · `@not(empty(item()))` |
| F4 | `For each candidate` | Apply to each | `body('Filter_candidates')` (concurrency off) |

### G. Inside `For each candidate` (`C` = `items('For_each_candidate')`)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| G1 | `Key_first` | Compose | `concat(L?['LicenseID'], '\|', C)` |
| G2 | `Get log first` | Get items | `Notification_Log` · Filter `LogKey eq '@{outputs('Key_first')}'` · Top 1 |
| G3 | `Key` | Compose | `if(empty(body('Get_log_first')?['value']), outputs('Key_first'), if(and(equals(C, 'EXPIRED'), outputs('IsMonday')), concat(outputs('Key_first'), '\|W', outputs('Monday')), ''))` |
| G4 | `Send?` | Condition | `not(empty(outputs('Key')))` is `true` |
| G5 | *(Yes)* `Get log key` | Get items | `Notification_Log` · Filter `LogKey eq '@{outputs('Key')}'` · Top 1 |
| G6 | *(Yes)* `Not logged?` | Condition | `empty(body('Get_log_key')?['value'])` is `true` |
| G7 | *(Yes)* `Subject_core` | Compose | expression below |
| G8 | *(Yes)* `Real_To` | Compose | `concat(L?['RenewalOwner']?['Email'], ';', L?['LicenseOwner']?['Email'])` |
| G9 | *(Yes)* `Real_CC` | Compose | `if(contains(createArray('7', 'EXPIRED'), C), outputs('Config')?['EscalationDL'], if(equals(C, '30'), outputs('TechOwnersCC'), ''))` |
| G10 | *(Yes)* `Mail_To`, `Mail_CC`, `Mail_Prefix` | Compose | Common pattern §6 with `Real_To`, `Real_CC` |
| G11 | *(Yes)* `Send email` | Send an email (V2) | To `outputs('Mail_To')` · CC `outputs('Mail_CC')` · Subject `@{outputs('Mail_Prefix')}[SCBX App Registry] @{outputs('Subject_core')}` · Body: template below · Importance `if(contains(createArray('7', 'EXPIRED'), C), 'High', 'Normal')` |
| G12 | *(Yes)* `Teams?` | Condition | `contains(createArray('30', '7', 'EXPIRED'), C)` is `true` |
| G13 | *(Yes)* `Post card` | Post card in a chat or channel | Common pattern §8. Card below |
| G14 | *(Yes, after G12)* `Create log` | Create item | Common pattern §7. Key `outputs('Key')`, Item ID `L?['LicenseID']`, Item Type `License`, Threshold `C` |

G7 `Subject_core`:

```
if(equals(C, 'NOTICE'),
   concat('Notice deadline in ', string(outputs('DaysToNotice')), ' days (', outputs('Notice_local'), ') — ', L?['LicenseID'], ' ', L?['Title']),
 if(equals(C, 'EXPIRED'),
   concat('EXPIRED ', string(mul(-1, outputs('Days'))), ' days ago — ', L?['LicenseID'], ' ', L?['Title']),
 if(equals(L?['AutoRenew'], true),
   concat('Auto-renews in ', string(outputs('Days')), ' days — act before ', outputs('Notice_local'), ' to cancel or change — ', L?['LicenseID'], ' ', L?['Title']),
   concat('License expiring in ', string(outputs('Days')), ' days — ', L?['LicenseID'], ' ', L?['Title']))))
```

G11 body (HTML, paste into the body in code view `</>`):

```html
@{if(outputs('Is_Live'), '', concat('<p style="color:#a00">TEST MODE — intended To: ', outputs('Real_To'), ' · CC: ', outputs('Real_CC'), '</p>'))}
<p><b>@{outputs('Subject_core')}</b></p>
<table cellpadding="4" style="border-collapse:collapse;font-family:Segoe UI,Arial;font-size:13px">
<tr><td><b>Expiry date</b></td><td>@{outputs('Expiry_local')}</td></tr>
<tr><td><b>Notice deadline</b></td><td>@{outputs('Notice_local')} (@{outputs('NoticeDays')} days' notice)</td></tr>
<tr><td><b>Auto-renew</b></td><td>@{if(equals(L?['AutoRenew'], true), 'Yes', 'No')}</td></tr>
<tr><td><b>Renewal owner</b></td><td>@{L?['RenewalOwner']?['DisplayName']}</td></tr>
<tr><td><b>Vendor</b></td><td>@{L?['Vendor']?['Value']}</td></tr>
<tr><td><b>Impacted applications</b></td><td>@{outputs('AppsHtml')}</td></tr>
<tr><td><b>Current status</b></td><td>@{outputs('NewStatus')}</td></tr>
</table>
<p>Action: update <b>Renewal Status</b> in the registry once renewal is in progress. When renewed, create a new record for the new term and set this one to <i>Renewed</i>.</p>
<p><a href="@{concat(outputs('Config')?['SiteUrl'], '/Lists/Licenses/DispForm.aspx?ID=', L?['ID'])}">Open @{L?['LicenseID']} in the registry</a></p>
```

(In the designer, replace `L` and `C` with the full `items('For_each_license')` and `items('For_each_candidate')`.)

G13 adaptive card:

```json
{
  "type": "AdaptiveCard", "version": "1.4",
  "body": [
    { "type": "TextBlock", "weight": "Bolder", "wrap": true,
      "color": "@{if(contains(createArray('7','EXPIRED'), items('For_each_candidate')), 'Attention', 'Warning')}",
      "text": "@{outputs('Mail_Prefix')}@{outputs('Subject_core')}" },
    { "type": "FactSet", "facts": [
      { "title": "Expiry", "value": "@{outputs('Expiry_local')}" },
      { "title": "Renewal owner", "value": "@{items('For_each_license')?['RenewalOwner']?['DisplayName']}" },
      { "title": "Status", "value": "@{outputs('NewStatus')}" },
      { "title": "Impacted apps", "value": "@{replace(replace(outputs('AppsHtml'), '<b>', '**'), '</b>', '**')}" } ] }
  ],
  "actions": [ { "type": "Action.OpenUrl", "title": "Open in registry",
    "url": "@{concat(outputs('Config')?['SiteUrl'], '/Lists/Licenses/DispForm.aspx?ID=', items('For_each_license')?['ID'])}" } ]
}
```

## Notes

- **Run time and requests:** only licenses inside their alert window enter the loop (B12a). A typical day evaluates 20–60 licenses at about 25 actions each, in a few minutes.
- **Changing thresholds:** `ExpiryThresholds` in Config can be changed without editing the flow, but the `ExpiryBand` choice values must contain a `≤<n>` value for each threshold.
- **Healthy items** outside the alert window are skipped by B12a. Their stored band stays `Healthy`, which is correct.
- **Go-live:** test-mode runs also write `Notification_Log` and set statuses. On the production site, keep F1 **off** until go-live (AR-73). If it ran in test mode there, delete the `Notification_Log` items before switching `NotifyMode` to `Live`, so real owners get their first alerts.
- **Renewal:** when an owner sets a record to `Renewed` or `Will Not Renew`, the record drops out of B9 and no further notifications are sent (T4).

## Tests

| Test | Data (test-data) | Expected |
|---|---|---|
| T1 | LIC-901 | 90-day email once; log `LIC-901\|90`; status Renewal Planning |
| T2 | LIC-902 | After moving the expiry to TODAY+58: 60-day email |
| T3 | LIC-903 | 30-day email lists 3 apps, APP-901 bold Critical; CC Technical Owners; Teams card |
| T4 | LIC-904 | Nothing |
| T5, T12 | LIC-905 | First EXPIRED email and card; status Expired; next emails only on Mondays (`\|W<date>`) |
| T10 | LIC-906 | NOTICE email; no threshold email (150 days) |
| T11 | LIC-909 | Version history: one update on day 1, none after |
| T13 | LIC-907 | Subject starts "Auto-renews in 60 days" |
| T19 | LIC-908 | Only the 30-day email |
