let
    Select = "ID,AppID,Title,Description,BusinessOwner/Title,BusinessOwner/EMail,TechnicalOwner/Title,TechnicalOwner/EMail,"
           & "SupportGroup,OwningUnitId,Criticality,CriticalityConfirmed,Lifecycle,HostingModel,CloudAccountRef,DataClassification,"
           & "InternetFacing,RTO,RPO,DRAvailable,ConsumingEntities,RepoURL,DocURL,GoLiveDate,RetirementDate,LastReviewDate,"
           & "NextReviewDate,Completeness,OwnerIssue,OwnerIssueNote",
    Source = fnSPItems("Applications", Select, "BusinessOwner,TechnicalOwner"),
    BO = Table.ExpandRecordColumn(Source, "BusinessOwner", {"Title", "EMail"}, {"BusinessOwner", "BusinessOwnerEmail"}),
    TO = Table.ExpandRecordColumn(BO, "TechnicalOwner", {"Title", "EMail"}, {"TechnicalOwner", "TechnicalOwnerEmail"}),
    Entities = Table.TransformColumns(TO, {{"ConsumingEntities", each if _ = null then null else Text.Combine(List.Transform(_, Text.From), ", "), type nullable text}}),
    Links = Table.TransformColumns(Entities, {
        {"RepoURL", each if _ = null then null else Record.FieldOrDefault(_, "Url", null), type nullable text},
        {"DocURL",  each if _ = null then null else Record.FieldOrDefault(_, "Url", null), type nullable text}}),
    Dates = Table.TransformColumns(Links, {
        {"GoLiveDate", fnBkkDate, type nullable date}, {"RetirementDate", fnBkkDate, type nullable date},
        {"LastReviewDate", fnBkkDate, type nullable date}, {"NextReviewDate", fnBkkDate, type nullable date}}),
    Typed = Table.TransformColumnTypes(Dates, {
        {"ID", Int64.Type}, {"AppID", type text}, {"Title", type text}, {"OwningUnitId", Int64.Type},
        {"CriticalityConfirmed", type logical}, {"InternetFacing", type logical}, {"OwnerIssue", type logical},
        {"RTO", type number}, {"RPO", type number}, {"Completeness", type number}}),
    WithUnit = Table.NestedJoin(Typed, {"OwningUnitId"}, Units, {"ID"}, "Unit", JoinKind.LeftOuter),
    UnitCols = Table.ExpandTableColumn(WithUnit, "Unit", {"UnitName", "UnitHead"}, {"OwningUnit", "UnitHead"}),
    Label = Table.AddColumn(UnitCols, "AppLabel", each [AppID] & " " & [Title], type text),
    CritSort = Table.AddColumn(Label, "CriticalitySort", each
        if [Criticality] = "Critical" then 1 else if [Criticality] = "High" then 2 else if [Criticality] = "Medium" then 3 else 4, Int64.Type),
    ItemUrl = Table.AddColumn(CritSort, "ItemUrl", each SiteUrl & "/Lists/Applications/DispForm.aspx?ID=" & Text.From([ID]), type text)
in
    ItemUrl
