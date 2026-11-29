let
    Source = fnSPItems("RefUnits", "ID,Title,UnitHead/Title,UnitHead/EMail", "UnitHead"),
    Expanded = Table.ExpandRecordColumn(Source, "UnitHead", {"Title", "EMail"}, {"UnitHead", "UnitHeadEmail"}),
    Renamed = Table.RenameColumns(Expanded, {{"Title", "UnitName"}}),
    Typed = Table.TransformColumnTypes(Renamed, {{"ID", Int64.Type}, {"UnitName", type text}, {"UnitHead", type text}, {"UnitHeadEmail", type text}})
in
    Typed
