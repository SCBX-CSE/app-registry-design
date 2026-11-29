# F2 — Weekly Application Review Reminder

Design v0.2 §7.2 · Breakdown AR-43 · Tests T6, T14

## Behaviour

Every Monday the flow picks every active application whose `NextReviewDate` is within 30 days or already past. It emails the Business and Technical Owner a summary with a **Confirm record** link. If the review is overdue by more than 30 days, it CCs the Owning Unit Head. Confirming means the owner sets **Last Reviewed** to today. F4 then sets the next review date to +365 days (T6).

## Trigger

**Recurrence**: Interval 1, Frequency Week, On these days *Monday*, At these hours `9`, minutes `0`, Time zone *(UTC+07:00) Bangkok*.

## Steps (inside `Scope Try`)

| # | Action | Type | Settings / expression |
|---|---|---|---|
| 1 | Config, `Today`, `Monday`, `Is_Live` | — | Common §3, §4, §6 |
| 2 | `Get items Due` | Get items | List `Applications` · Filter `Lifecycle ne 'Retired' and NextReviewDate le '@{formatDateTime(addDays(outputs('Today'), 30), 'yyyy-MM-dd')}'` · Top 5000 |
| 3 | `Get items Units` | Get items | List `Ref_Units` · Top 500 |
| 4 | `For each app` | Apply to each | `body('Get_items_Due')?['value']`. Below, `A` = `items('For_each_app')` |
| 4.1 | `Next_local` | Compose | `formatDateTime(convertFromUtc(A?['NextReviewDate'], 'SE Asia Standard Time'), 'yyyy-MM-dd')` |
| 4.2 | `DaysOverdue` | Compose | `div(sub(ticks(outputs('Today')), ticks(outputs('Next_local'))), 864000000000)` (negative = days until due) |
| 4.3 | `Key` | Compose | `concat(A?['AppID'], '\|REVIEW\|W', outputs('Monday'))` |
| 4.4 | `Get log` | Get items | `Notification_Log` · Filter `LogKey eq '@{outputs('Key')}'` · Top 1 |
| 4.5 | `Not sent?` | Condition | `empty(body('Get_log')?['value'])` is `true` |
| 4.6 | *(Yes)* `Filter unit` | Filter array | From `body('Get_items_Units')?['value']` · `@equals(item()?['ID'], A?['OwningUnit']?['Id'])` |
| 4.7 | *(Yes)* `UnitHead` | Compose | `coalesce(first(body('Filter_unit'))?['UnitHead']?['Email'], '')` |
| 4.8 | *(Yes)* `Real_To` | Compose | `concat(A?['BusinessOwner']?['Email'], ';', A?['TechnicalOwner']?['Email'])` |
| 4.9 | *(Yes)* `Real_CC` | Compose | `if(greater(outputs('DaysOverdue'), 30), concat(outputs('UnitHead'), ';', outputs('Config')?['EscalationDL']), '')` |
| 4.10 | *(Yes)* `Mail_To`, `Mail_CC`, `Mail_Prefix` | Compose | Common §6 |
| 4.11 | *(Yes)* `Subject_core` | Compose | `if(greater(outputs('DaysOverdue'), 0), concat('Annual review OVERDUE by ', string(outputs('DaysOverdue')), ' days — ', A?['AppID'], ' ', A?['Title']), concat('Annual review due in ', string(mul(-1, outputs('DaysOverdue'))), ' days — ', A?['AppID'], ' ', A?['Title']))` |
| 4.12 | *(Yes)* `Send email` | Send an email (V2) | To/CC from 4.10 · Subject `@{outputs('Mail_Prefix')}[SCBX App Registry] @{outputs('Subject_core')}` · Body below |
| 4.13 | *(Yes)* `Create log` | Create item | Key `outputs('Key')` · Item ID `A?['AppID']` · Item Type `Application` · Threshold `REVIEW` |

Email body:

```html
@{if(outputs('Is_Live'), '', concat('<p style="color:#a00">TEST MODE — intended To: ', outputs('Real_To'), ' · CC: ', outputs('Real_CC'), '</p>'))}
<p>Please review the registry record for <b>@{A?['AppID']} @{A?['Title']}</b> (review due @{outputs('Next_local')}).</p>
<table cellpadding="4" style="border-collapse:collapse;font-family:Segoe UI,Arial;font-size:13px">
<tr><td><b>Business owner</b></td><td>@{A?['BusinessOwner']?['DisplayName']}</td></tr>
<tr><td><b>Technical owner</b></td><td>@{A?['TechnicalOwner']?['DisplayName']}</td></tr>
<tr><td><b>Criticality</b></td><td>@{A?['Criticality']?['Value']}</td></tr>
<tr><td><b>Lifecycle</b></td><td>@{A?['Lifecycle']?['Value']}</td></tr>
<tr><td><b>Hosting</b></td><td>@{A?['HostingModel']?['Value']}</td></tr>
<tr><td><b>RTO / RPO (h)</b></td><td>@{A?['RTO']} / @{A?['RPO']}</td></tr>
<tr><td><b>Completeness</b></td><td>@{A?['Completeness']}%</td></tr>
</table>
<p><b>To confirm:</b> open the record, correct anything that has changed, set <b>Last Reviewed</b> to today, and save.</p>
<p><a href="@{concat(outputs('Config')?['SiteUrl'], '/Lists/Applications/EditForm.aspx?ID=', A?['ID'])}">Confirm record</a></p>
```

## Tests

| Test | Expected |
|---|---|
| T14 (APP-904, overdue 31 days) | Email to both owners, CC Unit Head + Escalation DL; subject says "OVERDUE by 31 days" |
| Re-run the same Monday | No second email (log key) |
| T6 | After the owner sets Last Reviewed to today, F4 sets Next Review Due = today + 365, and the app drops out of next Monday's run |
