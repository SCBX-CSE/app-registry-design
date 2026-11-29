// Refresh-time day counts are not stored; measures use [Today BKK] at query time.
let
    Select = "ID,LicenseID,Title,ItemType,TechnologyId,VendorId,LicenseModel,Quantity,StartDate,ExpiryDate,NoticePeriodDays,AutoRenew,"
           & "LicenseOwner/Title,RenewalOwner/Title,RenewalOwner/EMail,RenewalStatus,ExpiryBand,Completeness",
    Source = fnSPItems("Licenses", Select, "LicenseOwner,RenewalOwner"),
    LO = Table.ExpandRecordColumn(Source, "LicenseOwner", {"Title"}, {"LicenseOwner"}),
    RO = Table.ExpandRecordColumn(LO, "RenewalOwner", {"Title", "EMail"}, {"RenewalOwner", "RenewalOwnerEmail"}),
    Dates = Table.TransformColumns(RO, {{"StartDate", fnBkkDate, type nullable date}, {"ExpiryDate", fnBkkDate, type nullable date}}),
    Typed = Table.TransformColumnTypes(Dates, {
        {"ID", Int64.Type}, {"TechnologyId", Int64.Type}, {"VendorId", Int64.Type}, {"Quantity", type number},
        {"NoticePeriodDays", Int64.Type}, {"AutoRenew", type logical}, {"Completeness", type number}}),
    Notice = Table.AddColumn(Typed, "NoticeDeadline", each
        if [ExpiryDate] = null then null else Date.AddDays([ExpiryDate], -(if [NoticePeriodDays] = null then 0 else [NoticePeriodDays])), type nullable date),
    WithVendor = Table.NestedJoin(Notice, {"VendorId"}, Vendors, {"ID"}, "V", JoinKind.LeftOuter),
    VendorCol = Table.ExpandTableColumn(WithVendor, "V", {"VendorName"}, {"Vendor"}),
    Label = Table.AddColumn(VendorCol, "LicenseLabel", each [LicenseID] & " " & [Title], type text),
    Open = Table.AddColumn(Label, "IsOpen", each not List.Contains({"Renewed", "Will Not Renew"}, [RenewalStatus]), type logical),
    ItemUrl = Table.AddColumn(Open, "ItemUrl", each SiteUrl & "/Lists/Licenses/DispForm.aspx?ID=" & Text.From([ID]), type text)
in
    ItemUrl
