let
    Select = "ID,TechID,Title,VendorId,TechType,Version,EndOfSupportDate,TechOwner/Title,TechOwner/EMail,Standard,Completeness,OwnerIssue",
    Source = fnSPItems("Technology", Select, "TechOwner"),
    Owner = Table.ExpandRecordColumn(Source, "TechOwner", {"Title", "EMail"}, {"TechOwner", "TechOwnerEmail"}),
    Dates = Table.TransformColumns(Owner, {{"EndOfSupportDate", fnBkkDate, type nullable date}}),
    Typed = Table.TransformColumnTypes(Dates, {{"ID", Int64.Type}, {"VendorId", Int64.Type}, {"Completeness", type number}, {"OwnerIssue", type logical}}),
    WithVendor = Table.NestedJoin(Typed, {"VendorId"}, Vendors, {"ID"}, "V", JoinKind.LeftOuter),
    VendorCol = Table.ExpandTableColumn(WithVendor, "V", {"VendorName"}, {"Vendor"}),
    Label = Table.AddColumn(VendorCol, "TechLabel", each [TechID] & " " & [Title] & (if [Version] = null then "" else " " & [Version]), type text)
in
    Label
