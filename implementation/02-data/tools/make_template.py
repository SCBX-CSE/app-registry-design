"""Builds the data collection template (and, with --test, the test-data workbook from test-data/*.csv).
Usage: python make_template.py <out.xlsx> [--test <csv-folder>]"""
import sys, csv, os
from openpyxl.worksheet.table import Table, TableStyleInfo
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.comments import Comment
from openpyxl.worksheet.datavalidation import DataValidation
from openpyxl.utils import get_column_letter

out = sys.argv[1]
ROWS = 500
CH = {
 "Criticality":["Critical","High","Medium","Low"],
 "Lifecycle":["Planned","In Development","Production","Retiring","Retired"],
 "HostingModel":["Azure","AWS","GCP","On-Premises","SaaS","Hybrid"],
 "DataClassification":["Public","Internal","Confidential","Restricted"],
 "SupportGroup":["SCBX Support - Applications","SCBX Support - Infrastructure","Vendor Managed"],
 "YesNo":["Yes","No"],
 "DRAvailable":["Yes","No","Partial","N/A"],
 "TechType":["Operating System","Database","Middleware","Security","Monitoring","Network Appliance","SaaS","PaaS Service","Library-Framework","Other"],
 "Standard":["Approved","Tolerated","Deprecated","Prohibited"],
 "ItemType":["Software License","SaaS Subscription","Support & Maintenance","SSL-TLS Certificate","Domain","Hardware Warranty","Cloud Commitment","Other"],
 "LicenseModel":["Perpetual","Subscription","Per-core","Per-user","Enterprise","Other"],
 "RenewalStatus":["Active","Renewal Planning","Renewal In Progress","Renewed","Will Not Renew","Expired"],
}
# (header, required, kind, note)  kind: text|email|date|number|list:<name>|ref:<sheet>|url
SHEETS = {
"Applications":[
 ("AppID",False,"text","APP-### (e.g. APP-001). Leave blank to let the registry assign one."),
 ("ApplicationName",True,"text","Application name."),
 ("Description",True,"text","1-3 sentences on business purpose."),
 ("BusinessOwnerEmail",True,"email","Work email of the Business Owner (Entra ID user)."),
 ("TechnicalOwnerEmail",True,"email","Work email of the Technical Owner (Entra ID user)."),
 ("SupportGroup",True,"list:SupportGroup","Support team / JSM queue."),
 ("OwningUnit",True,"ref:Units","SCBX unit that owns the application. Add new units on the Units sheet."),
 ("Criticality",True,"list:Criticality","Business criticality. Will be confirmed against BIA definitions later."),
 ("Lifecycle",True,"list:Lifecycle",""),
 ("HostingModel",True,"list:HostingModel",""),
 ("CloudAccountRef",False,"text","Azure subscription / AWS account / GCP project name or ID."),
 ("DataClassification",True,"list:DataClassification","Per SCBX data classification standard."),
 ("InternetFacing",True,"list:YesNo",""),
 ("RTO",False,"number","Recovery Time Objective in hours. Required for Critical/High."),
 ("RPO",False,"number","Recovery Point Objective in hours. Required for Critical/High."),
 ("DRAvailable",False,"list:DRAvailable",""),
 ("ConsumingEntities",False,"text","Entities that use the app, separated by ; (e.g. SCBX;SCB)."),
 ("RepoURL",False,"url","Source repository link."),
 ("DocURL",False,"url","Architecture document link (Confluence / SharePoint)."),
 ("GoLiveDate",False,"date","yyyy-mm-dd"),
 ("RetirementDate",False,"date","yyyy-mm-dd. Required when Lifecycle = Retiring."),
 ("LastReviewDate",True,"date","yyyy-mm-dd. Date the owner last confirmed this record (use today when you fill it in)."),
 ("Remarks",False,"text",""),
],
"Technology":[
 ("TechID",False,"text","TEC-### (e.g. TEC-001). Leave blank to let the registry assign one."),
 ("ProductName",True,"text","e.g. Red Hat Enterprise Linux."),
 ("Vendor",True,"ref:Vendors","Add new vendors on the Vendors sheet."),
 ("TechType",True,"list:TechType",""),
 ("Version",False,"text",""),
 ("EndOfSupportDate",False,"date","yyyy-mm-dd. Vendor end of (extended) support."),
 ("TechOwnerEmail",True,"email","Platform or technology owner (user or mail-enabled group)."),
 ("Standard",False,"list:Standard",""),
 ("Remarks",False,"text",""),
],
"Licenses":[
 ("LicenseID",False,"text","LIC-### (e.g. LIC-001). Leave blank to let the registry assign one."),
 ("Title",True,"text","Short name, e.g. RHEL Subscription FY2027."),
 ("ItemType",True,"list:ItemType",""),
 ("TechID",False,"ref:Technology","Technology covered. Required except for Domain and Cloud Commitment."),
 ("RelatedAppIDs",False,"text","Only for application-specific contracts. AppIDs separated by ; (e.g. APP-002;APP-017)."),
 ("Vendor",True,"ref:Vendors",""),
 ("LicenseModel",False,"list:LicenseModel",""),
 ("Quantity",False,"number",""),
 ("StartDate",True,"date","yyyy-mm-dd"),
 ("ExpiryDate",True,"date","yyyy-mm-dd. Perpetual licenses: use the support end date."),
 ("NoticePeriodDays",True,"number","Days of notice the vendor needs to cancel or change. 0 if none (e.g. certificates). Default 90."),
 ("AutoRenew",True,"list:YesNo",""),
 ("ContractRef",False,"text","PO or contract number."),
 ("LicenseOwnerEmail",True,"email","Accountable owner."),
 ("RenewalOwnerEmail",True,"email","Person who executes the renewal."),
 ("RenewalStatus",True,"list:RenewalStatus","Usually Active."),
 ("Remarks",False,"text","Do NOT put license keys or passwords here."),
],
"AppTechMap":[
 ("AppID",True,"ref:Applications",""),
 ("TechID",True,"ref:Technology",""),
 ("Environment",False,"text","Prod, Non-Prod, DR separated by ; (e.g. Prod;DR)."),
 ("UsageNote",False,"text","e.g. Primary DB."),
],
"LicenseFinancials":[
 ("LicenseID",True,"ref:Licenses","Procurement / Finance only. This sheet is stored in a restricted list."),
 ("AnnualCostTHB",False,"number","Annual cost in THB."),
 ("ContractDocLink",False,"url","Link to the contract in the restricted procurement library."),
 ("Remarks",False,"text",""),
],
"Vendors":[
 ("VendorName",True,"text","Unique vendor name."),
 ("AccountManager",False,"text",""),
 ("SupportContact",False,"text",""),
 ("Remarks",False,"text",""),
],
"Units":[
 ("UnitName",True,"text","Unique SCBX unit name."),
 ("UnitHeadEmail",False,"email","Unit Head (receives escalations)."),
],
}
WHO = {"Applications":"Application owners (pre-filled by CCoE)","Technology":"Technology owners / CCoE",
       "Licenses":"Procurement + license owners","AppTechMap":"Technical owners","LicenseFinancials":"Procurement / Finance only",
       "Vendors":"CCoE / Procurement","Units":"CCoE"}

wb = Workbook()
ins = wb.active; ins.title = "Instructions"
lists = wb.create_sheet("_Lists")
col = 1; ranges = {}
for name, vals in CH.items():
    lists.cell(1, col, name).font = Font(bold=True)
    for i, v in enumerate(vals, start=2): lists.cell(i, col, v)
    L = get_column_letter(col)
    ranges[name] = f"_Lists!${L}$2:${L}${len(vals)+1}"
    col += 1
lists.sheet_state = "hidden"

hdr_req = PatternFill("solid", fgColor="C00000"); hdr_opt = PatternFill("solid", fgColor="1F4E78")
white = Font(bold=True, color="FFFFFF")
for sname, cols in SHEETS.items():
    ws = wb.create_sheet(sname)
    for c, (h, req, kind, note) in enumerate(cols, start=1):
        cell = ws.cell(1, c, h); cell.font = white; cell.fill = hdr_req if req else hdr_opt
        cell.alignment = Alignment(vertical="center")
        txt = ("REQUIRED. " if req else "Optional. ") + note
        cell.comment = Comment(txt.strip(), "CCoE Registry")
        L = get_column_letter(c)
        ws.column_dimensions[L].width = max(14, min(40, len(h) + 6))
        rng = f"{L}2:{L}{ROWS+1}"
        dv = None
        if kind.startswith("list:"):
            dv = DataValidation(type="list", formula1="=" + ranges[kind[5:]], allow_blank=True)
        elif kind.startswith("ref:"):
            tgt = kind[4:]
            dv = DataValidation(type="list", formula1=f"={tgt}!$A$2:$A${ROWS+1}", allow_blank=True)
            dv.showErrorMessage = True
            dv.errorTitle = "Not found"; dv.error = f"Value must exist in column A of the {tgt} sheet."
        elif kind == "date":
            dv = DataValidation(type="date", operator="greaterThan", formula1="DATE(1990,1,1)", allow_blank=True)
            dv.error = "Enter a date (yyyy-mm-dd)."; dv.showErrorMessage = True
            for r in range(2, ROWS+2): ws.cell(r, c).number_format = "yyyy-mm-dd"
        elif kind == "number":
            dv = DataValidation(type="decimal", operator="greaterThanOrEqual", formula1="0", allow_blank=True)
            dv.error = "Enter a number of 0 or more."; dv.showErrorMessage = True
        if dv is not None:
            if kind.startswith("list:"):
                dv.showErrorMessage = True; dv.errorTitle = "Invalid value"; dv.error = "Choose a value from the list."
            ws.add_data_validation(dv); dv.add(rng)
    ws.freeze_panes = "B2" if sname in ("Applications","Technology","Licenses") else "A2"
    ws.auto_filter.ref = f"A1:{get_column_letter(len(cols))}1"

# Instructions
ins.column_dimensions["A"].width = 22; ins.column_dimensions["B"].width = 18
ins.column_dimensions["C"].width = 10; ins.column_dimensions["D"].width = 90
rows = [
 ("SCBX Application & Technology Registry — Data Collection Template",),
 ("Version 0.2 · Design: app_registry_design_v0.2.md · Import with implementation/02-data/Import-AppRegistryData.ps1",),
 ("",),
 ("How to fill in",),
 ("1. Red column headers are required; blue are optional. Hover a header to see guidance.",),
 ("2. Use the drop-downs. Dates must be real dates (shown as yyyy-mm-dd).",),
 ("3. Owners must be work email addresses of active Entra ID users (or mail-enabled groups for Tech Owner).",),
 ("4. Fill Vendors and Units first: Applications, Technology and Licenses pick from them.",),
 ("5. Leave AppID / TechID / LicenseID blank for new items if you do not have IDs; CCoE assigns them before import.",),
 ("6. Never enter passwords, license keys or secrets. Cost data goes on LicenseFinancials only (Procurement / Finance).",),
 ("7. Multiple values (ConsumingEntities, RelatedAppIDs, Environment) are separated by a semicolon ;",),
 ("",),
 ("Sheet","Filled by","Columns","Purpose"),
]
desc = {"Applications":"One row per SCBX application (about 50).","Technology":"Software, platforms, SaaS used by applications.",
        "Licenses":"Licenses, subscriptions, support contracts, certificates, domains, warranties.",
        "AppTechMap":"Which application uses which technology (one row per pair).",
        "LicenseFinancials":"Annual cost and contract document link (restricted).",
        "Vendors":"Vendor master.","Units":"SCBX units and Unit Heads."}
for s in SHEETS: rows.append((s, WHO[s], str(len(SHEETS[s])), desc[s]))
rows += [("",), ("Field dictionary",), ("Sheet","Column","Required","Guidance")]
for s, cols in SHEETS.items():
    for (h, req, kind, note) in cols:
        rows.append((s, h, "Yes" if req else "", note))
for r, vals in enumerate(rows, start=1):
    for c, v in enumerate(vals, start=1):
        ins.cell(r, c, v)
ins["A1"].font = Font(bold=True, size=14)
for r, vals in enumerate(rows, start=1):
    if vals and vals[0] in ("How to fill in","Field dictionary"): ins.cell(r,1).font = Font(bold=True, size=12)
    if vals and vals[0] == "Sheet":
        for c in range(1,5): ins.cell(r,c).font = Font(bold=True)
# order sheets: Instructions, Units, Vendors, Applications, Technology, Licenses, AppTechMap, LicenseFinancials, _Lists
order = ["Instructions","Units","Vendors","Applications","Technology","Licenses","AppTechMap","LicenseFinancials","_Lists"]
wb._sheets = [wb[n] for n in order]
# Optional: fill with test data (values written as text, e.g. TODAY+89 and {OWNER1})
if "--test" in sys.argv:
    folder = sys.argv[sys.argv.index("--test") + 1]
    for sname in SHEETS:
        f = os.path.join(folder, sname + ".csv")
        if not os.path.exists(f): continue
        with open(f, encoding="utf-8") as fh:
            rows = list(csv.reader(fh))[1:]
        ws = wb[sname]
        for r, row in enumerate(rows, start=2):
            for c, v in enumerate(row, start=1):
                ws.cell(r, c, v if v != "" else None)
# Excel tables (needed by the Power Automate Excel connector): tbl<Sheet>
for sname, cols in SHEETS.items():
    ws = wb[sname]
    last = 2
    for r in range(2, ws.max_row + 1):
        if any(ws.cell(r, c).value not in (None, "") for c in range(1, len(cols) + 1)): last = max(last, r)
    t = Table(displayName="tbl" + sname, ref=f"A1:{get_column_letter(len(cols))}{last}")
    t.tableStyleInfo = TableStyleInfo(name="TableStyleLight1", showRowStripes=True)
    ws.add_table(t)
    ws.auto_filter.ref = None
wb.save(out)
print("saved", out)
