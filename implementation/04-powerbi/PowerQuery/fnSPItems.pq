// fnSPItems: reads a registry list through SharePoint REST (odata=nometadata).
// listUrl: list URL segment (e.g. "Applications"); select: $select; expand: $expand or null.
// Uses Web.Contents with a static base URL + RelativePath so scheduled refresh works in the service.
(listUrl as text, select as text, optional expand as nullable text) as table =>
let
    BaseQuery = [#"$top" = "5000", #"$select" = select],
    Query = if expand = null then BaseQuery else BaseQuery & [#"$expand" = expand],
    Response = Json.Document(
        Web.Contents(
            SiteUrl,
            [
                RelativePath = "_api/web/GetList('" & SiteRelUrl & "/Lists/" & listUrl & "')/items",
                Query = Query,
                Headers = [Accept = "application/json;odata=nometadata"]
            ]
        )
    ),
    Rows = Response[value],
    Result = Table.FromRecords(Rows, null, MissingField.UseNull)
in
    Result
