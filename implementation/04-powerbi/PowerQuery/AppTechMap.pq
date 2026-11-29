let
    Source = fnSPItems("AppTechMap", "ID,Title,ApplicationId,TechnologyId,Environment,UsageNote", null),
    Env = Table.TransformColumns(Source, {{"Environment", each if _ = null then null else Text.Combine(List.Transform(_, Text.From), ", "), type nullable text}}),
    Typed = Table.TransformColumnTypes(Env, {{"ID", Int64.Type}, {"ApplicationId", Int64.Type}, {"TechnologyId", Int64.Type}})
in
    Typed
