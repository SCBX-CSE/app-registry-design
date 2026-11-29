// Bridge for application-specific contracts (Licenses.RelatedApplication multi-lookup).
let
    Source = fnSPItems("Licenses", "ID,RelatedApplicationId", null),
    NonEmpty = Table.SelectRows(Source, each [RelatedApplicationId] <> null and List.Count([RelatedApplicationId]) > 0),
    Expanded = Table.ExpandListColumn(NonEmpty, "RelatedApplicationId"),
    Renamed = Table.RenameColumns(Expanded, {{"ID", "LicenseItemId"}, {"RelatedApplicationId", "ApplicationId"}}),
    Typed = Table.TransformColumnTypes(Renamed, {{"LicenseItemId", Int64.Type}, {"ApplicationId", Int64.Type}})
in
    Typed
