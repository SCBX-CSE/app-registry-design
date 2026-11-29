// RESTRICTED: use only in the separate cost report shared with AppReg-Finance and AppReg-Admins.
let
    Source = fnSPItems("LicenseFinancials", "ID,Title,AnnualCost,ContractDoc", null),
    Renamed = Table.RenameColumns(Source, {{"Title", "LicenseID"}}),
    Link = Table.TransformColumns(Renamed, {{"ContractDoc", each if _ = null then null else Record.FieldOrDefault(_, "Url", null), type nullable text}}),
    Typed = Table.TransformColumnTypes(Link, {{"ID", Int64.Type}, {"AnnualCost", Currency.Type}})
in
    Typed
