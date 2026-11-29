let
    Source = fnSPItems("RefVendors", "ID,Title", null),
    Renamed = Table.RenameColumns(Source, {{"Title", "VendorName"}}),
    Typed = Table.TransformColumnTypes(Renamed, {{"ID", Int64.Type}, {"VendorName", type text}})
in
    Typed
