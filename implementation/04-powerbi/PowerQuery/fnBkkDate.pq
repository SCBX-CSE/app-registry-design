// fnBkkDate: SharePoint returns date-only values as UTC (e.g. 2026-12-30T17:00:00Z for 31 Dec 2026 in Bangkok).
// Convert to the Bangkok calendar date.
(v as any) as nullable date =>
    if v = null or v = "" then null
    else Date.From(DateTimeZone.SwitchZone(DateTimeZone.From(v), 7))
