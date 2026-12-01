"""
Builds registry-definition.json for the F0 setup flow.

Single place that describes the registry lists for the no-PowerShell route. Mirrors
Provision-AppRegistry.ps1 (design v0.2 §5, §6). If you change a column, change both.

Usage:  python build_definition.py  (writes ../registry-definition.json)
"""
import json, uuid, pathlib
from xml.sax.saxutils import escape, quoteattr

HERE = pathlib.Path(__file__).resolve().parent
NS = uuid.UUID("6f1d2c1e-6a0b-4d7c-9a51-0b7f3a1c2d90")  # stable field IDs across tenants
LOOKUP = "__LOOKUP_LIST_ID__"

CH = {
 "Criticality": ["Critical", "High", "Medium", "Low"],
 "Lifecycle": ["Planned", "In Development", "Production", "Retiring", "Retired"],
 "HostingModel": ["Azure", "AWS", "GCP", "On-Premises", "SaaS", "Hybrid"],
 "DataClassification": ["Public", "Internal", "Confidential", "Restricted"],
 "SupportGroup": ["SCBX Support - Applications", "SCBX Support - Infrastructure", "Vendor Managed"],
 "DRAvailable": ["Yes", "No", "Partial", "N/A"],
 "ConsumingEntities": ["SCBX"],
 "TechType": ["Operating System", "Database", "Middleware", "Security", "Monitoring", "Network Appliance",
              "SaaS", "PaaS Service", "Library-Framework", "Other"],
 "Standard": ["Approved", "Tolerated", "Deprecated", "Prohibited"],
 "ItemType": ["Software License", "SaaS Subscription", "Support & Maintenance", "SSL-TLS Certificate",
              "Domain", "Hardware Warranty", "Cloud Commitment", "Other"],
 "LicenseModel": ["Perpetual", "Subscription", "Per-core", "Per-user", "Enterprise", "Other"],
 "RenewalStatus": ["Active", "Renewal Planning", "Renewal In Progress", "Renewed", "Will Not Renew", "Expired"],
 "ExpiryBand": ["Healthy", "≤90", "≤60", "≤30", "≤7", "Expired"],
 "Environment": ["Prod", "Non-Prod", "DR"],
 "LogItemType": ["License", "Application", "Technology"],
}

def fid(list_key, name):
    return "{" + str(uuid.uuid5(NS, f"{list_key}.{name}")) + "}"

def field(list_key, name, display, ftype, required=False, unique=False, indexed=False, hide=False,
          attrs=None, inner="", lookup=None):
    a = {"ID": fid(list_key, name), "Type": ftype, "Name": name, "StaticName": name,
         "DisplayName": display, "Required": "TRUE" if required else "FALSE"}
    if unique: a["EnforceUniqueValues"] = "TRUE"; a["Indexed"] = "TRUE"
    elif indexed: a["Indexed"] = "TRUE"
    if hide: a["ShowInNewForm"] = "FALSE"; a["ShowInEditForm"] = "FALSE"
    a.update(attrs or {})
    xml = "<Field " + " ".join(f"{k}={quoteattr(str(v))}" for k, v in a.items()) + ">" + inner + "</Field>"
    return {"name": name, "lookupList": lookup,
            "body": {"parameters": {"__metadata": {"type": "SP.XmlSchemaFieldCreationInformation"},
                                    "SchemaXml": xml, "Options": 24}}}

def choices(vals, default=None):
    s = "<CHOICES>" + "".join(f"<CHOICE>{escape(v)}</CHOICE>" for v in vals) + "</CHOICES>"
    return s + (f"<Default>{escape(default)}</Default>" if default else "")

def choice(k, name, disp, key, required=False, multi=False, fill=False, default=None, hide=False):
    attrs = {"FillInChoice": "TRUE" if fill else "FALSE"}
    if not multi: attrs["Format"] = "Dropdown"
    return field(k, name, disp, "MultiChoice" if multi else "Choice", required=required, hide=hide,
                 attrs=attrs, inner=choices(CH[key], default))

def date(k, name, disp, required=False, indexed=False, hide=False):
    return field(k, name, disp, "DateTime", required=required, indexed=indexed, hide=hide, attrs={"Format": "DateOnly"})

def person(k, name, disp, required=False, groups=False):
    return field(k, name, disp, "User", required=required,
                 attrs={"UserSelectionMode": "PeopleAndGroups" if groups else "PeopleOnly", "UserSelectionScope": "0", "ShowField": "ImnName"})

def lookup(k, name, disp, target, show="Title", required=False, multi=False):
    attrs = {"List": "{" + LOOKUP + "}", "ShowField": show}
    if multi: attrs["Mult"] = "TRUE"
    return field(k, name, disp, "LookupMulti" if multi else "Lookup", required=required, attrs=attrs, lookup=target)

def boolean(k, name, disp, hide=False):
    return field(k, name, disp, "Boolean", hide=hide, inner="<Default>0</Default>")

def note(k, name, disp, required=False):
    return field(k, name, disp, "Note", required=required, attrs={"NumLines": "4", "RichText": "FALSE"})

def text(k, name, disp, required=False, unique=False, indexed=False, hide=False, maxlen=None):
    return field(k, name, disp, "Text", required=required, unique=unique, indexed=indexed, hide=hide,
                 attrs={"MaxLength": str(maxlen)} if maxlen else None)

def number(k, name, disp, required=False, hide=False, mn="0", mx=None, dec="0", default=None):
    attrs = {"Min": mn, "Decimals": dec}
    if mx: attrs["Max"] = mx
    return field(k, name, disp, "Number", required=required, hide=hide, attrs=attrs,
                 inner=f"<Default>{default}</Default>" if default is not None else "")

def url(k, name, disp):
    return field(k, name, disp, "URL", attrs={"Format": "Hyperlink"})

# ---- CAML helpers ------------------------------------------------------------------------------
def eq(f, t, v):  return f"<Eq><FieldRef Name='{f}'/><Value Type='{t}'>{escape(v)}</Value></Eq>"
def neq(f, t, v): return f"<Neq><FieldRef Name='{f}'/><Value Type='{t}'>{escape(v)}</Value></Neq>"
def isnull(f):    return f"<IsNull><FieldRef Name='{f}'/></IsNull>"
def me(f):        return f"<Eq><FieldRef Name='{f}' LookupId='TRUE'/><Value Type='Integer'><UserID Type='Integer'/></Value></Eq>"
def dop(op, f, off): return f"<{op}><FieldRef Name='{f}'/><Value Type='DateTime'><Today OffsetDays='{off}'/></Value></{op}>"
def join(op, cs):
    acc = f"<{op}>{cs[0]}{cs[1]}</{op}>"
    for c in cs[2:]: acc = f"<{op}>{acc}{c}</{op}>"
    return acc
def AND(*c): return c[0] if len(c) == 1 else join("And", list(c))
def OR(*c):  return c[0] if len(c) == 1 else join("Or", list(c))
def q(where, order, asc=True):
    return f"<OrderBy><FieldRef Name='{order}' Ascending='{'TRUE' if asc else 'FALSE'}'/></OrderBy><Where>{where}</Where>"
def view(title, fields, query, default=False):
    return {"title": title, "default": default, "fields": fields, "query": query}

def formatter(mapping):
    expr = "''"
    for val, cls in reversed(mapping):
        expr = f"if(@currentField == '{val}', '{cls}', {expr})"
    return json.dumps({"$schema": "https://developer.microsoft.com/json-schemas/sp/v2/column-formatting.schema.json",
                       "elmType": "div", "attributes": {"class": "=" + expr},
                       "children": [{"elmType": "span", "style": {"padding": "0 4px"}, "txtContent": "@currentField"}]},
                      ensure_ascii=False)

# ---- Lists -------------------------------------------------------------------------------------
L = []
k = "RefUnits"
L.append({"key": k, "title": "Ref_Units", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Unit Name", "required": True, "unique": True},
          "fields": [person(k, "UnitHead", "Unit Head")]})
k = "RefVendors"
L.append({"key": k, "title": "Ref_Vendors", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Vendor Name", "required": True, "unique": True},
          "fields": [text(k, "AccountManager", "Account Manager"), text(k, "SupportContact", "Support Contact"), note(k, "Remarks", "Remarks")]})
k = "Config"
L.append({"key": k, "title": "Config", "template": 100, "quickLaunch": False,
          "titleField": {"title": "Key", "required": True, "unique": True},
          "fields": [note(k, "ConfigValue", "Value"), note(k, "ConfigDescription", "Description")]})
k = "NotificationLog"
L.append({"key": k, "title": "Notification_Log", "template": 100, "quickLaunch": False,
          "titleField": {"title": "Summary", "required": False},
          "fields": [text(k, "LogKey", "Log Key", required=True, unique=True, maxlen=120),
                     text(k, "ItemID", "Item ID", indexed=True),
                     choice(k, "LogItemType", "Item Type", "LogItemType"),
                     text(k, "Threshold", "Threshold"), note(k, "Recipients", "Recipients"),
                     field(k, "SentOn", "Sent On", "DateTime", attrs={"Format": "DateTime"}),
                     text(k, "FlowRunID", "Flow Run ID")]})
k = "Technology"
L.append({"key": k, "title": "Technology", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Product Name", "required": True},
          "fields": [text(k, "TechID", "Tech ID", unique=True, maxlen=20),
                     lookup(k, "Vendor", "Vendor", "RefVendors", required=True),
                     choice(k, "TechType", "Tech Type", "TechType", required=True),
                     text(k, "Version", "Version"),
                     date(k, "EndOfSupportDate", "End of Support Date"),
                     person(k, "TechOwner", "Tech Owner", required=True, groups=True),
                     choice(k, "Standard", "Standard", "Standard"),
                     number(k, "Completeness", "Record Completeness %", hide=True, mx="100"),
                     boolean(k, "OwnerIssue", "Owner Issue", hide=True),
                     note(k, "Remarks", "Remarks")],
          "views": [view("End of Support within 12 months",
                         ["TechID", "LinkTitle", "Vendor", "TechType", "Version", "EndOfSupportDate", "TechOwner", "Standard"],
                         q(dop("Leq", "EndOfSupportDate", 365), "EndOfSupportDate"))]})
k = "Applications"
notRetired = neq("Lifecycle", "Choice", "Retired")
appF = ["AppID", "LinkTitle", "BusinessOwner", "TechnicalOwner", "OwningUnit", "Criticality", "Lifecycle", "HostingModel", "NextReviewDate", "Completeness"]
L.append({"key": k, "title": "Applications", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Application Name", "required": True},
          "fields": [text(k, "AppID", "App ID", unique=True, maxlen=20),
                     note(k, "Description", "Description", required=True),
                     person(k, "BusinessOwner", "Business Owner", required=True),
                     person(k, "TechnicalOwner", "Technical Owner", required=True),
                     choice(k, "SupportGroup", "Support Group", "SupportGroup", required=True, fill=True),
                     lookup(k, "OwningUnit", "Owning SCBX Unit", "RefUnits", required=True),
                     choice(k, "Criticality", "Business Criticality", "Criticality", required=True),
                     boolean(k, "CriticalityConfirmed", "Criticality Confirmed"),
                     choice(k, "Lifecycle", "Lifecycle Status", "Lifecycle", required=True),
                     choice(k, "HostingModel", "Hosting Model", "HostingModel", required=True),
                     text(k, "CloudAccountRef", "Subscription / Account / Project"),
                     choice(k, "DataClassification", "Data Classification", "DataClassification", required=True),
                     boolean(k, "InternetFacing", "Internet Facing"),
                     number(k, "RTO", "RTO (hours)", dec="1"),
                     number(k, "RPO", "RPO (hours)", dec="1"),
                     choice(k, "DRAvailable", "DR in Place", "DRAvailable"),
                     choice(k, "ConsumingEntities", "Consuming Entities", "ConsumingEntities", multi=True, fill=True),
                     url(k, "RepoURL", "Source Repository"),
                     url(k, "DocURL", "Architecture Doc"),
                     date(k, "GoLiveDate", "Go-Live Date"),
                     date(k, "RetirementDate", "Planned Retirement"),
                     date(k, "LastReviewDate", "Last Reviewed", required=True),
                     date(k, "NextReviewDate", "Next Review Due", indexed=True, hide=True),
                     number(k, "Completeness", "Record Completeness %", hide=True, mx="100"),
                     boolean(k, "OwnerIssue", "Owner Issue", hide=True),
                     text(k, "OwnerIssueNote", "Owner Issue Detail", hide=True),
                     note(k, "Remarks", "Remarks")],
          "views": [view("All Active", appF, q(notRetired, "AppID"), default=True),
                    view("My Applications", appF, q(OR(me("BusinessOwner"), me("TechnicalOwner")), "AppID")),
                    view("Review Overdue", appF, q(AND(dop("Lt", "NextReviewDate", 0), notRetired), "NextReviewDate")),
                    view("Critical without DR-RTO", ["AppID", "LinkTitle", "TechnicalOwner", "Criticality", "DRAvailable", "RTO", "RPO", "Lifecycle"],
                         q(AND(eq("Criticality", "Choice", "Critical"), OR(neq("DRAvailable", "Choice", "Yes"), isnull("DRAvailable"), isnull("RTO")), notRetired), "AppID")),
                    view("Owner Issue", ["AppID", "LinkTitle", "BusinessOwner", "TechnicalOwner", "OwningUnit", "OwnerIssueNote"],
                         q(eq("OwnerIssue", "Boolean", "1"), "AppID")),
                    view("Criticality Unconfirmed", ["AppID", "LinkTitle", "BusinessOwner", "OwningUnit", "Criticality", "CriticalityConfirmed"],
                         q(AND(OR(eq("CriticalityConfirmed", "Boolean", "0"), isnull("CriticalityConfirmed")), notRetired), "AppID"))],
          "formatters": [{"field": "Criticality", "json": formatter([("Critical", "sp-field-severity--blocked"), ("High", "sp-field-severity--severeWarning"),
                                                                     ("Medium", "sp-field-severity--warning"), ("Low", "sp-field-severity--good")])}]})
k = "Licenses"
openR = AND(neq("RenewalStatus", "Choice", "Renewed"), neq("RenewalStatus", "Choice", "Will Not Renew"))
licF = ["LicenseID", "LinkTitle", "ItemType", "Technology", "Vendor", "ExpiryDate", "NoticeDeadline", "RenewalOwner", "RenewalStatus", "ExpiryBand"]
calc = {"name": "NoticeDeadline", "lookupList": None,
        "body": {"parameters": {"__metadata": {"type": "SP.XmlSchemaFieldCreationInformation"}, "Options": 24,
                 "SchemaXml": f'<Field ID="{fid(k, "NoticeDeadline")}" Type="Calculated" Name="NoticeDeadline" StaticName="NoticeDeadline" '
                              f'DisplayName="Notice Deadline" ResultType="DateTime" Format="DateOnly" ReadOnly="TRUE">'
                              f'<Formula>=[Expiry Date]-[Notice Period (days)]</Formula>'
                              f'<FieldRefs><FieldRef Name="ExpiryDate"/><FieldRef Name="NoticePeriodDays"/></FieldRefs></Field>'}}}
L.append({"key": k, "title": "Licenses & Contracts", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Title", "required": True},
          "fields": [text(k, "LicenseID", "License ID", unique=True, maxlen=20),
                     choice(k, "ItemType", "Item Type", "ItemType", required=True),
                     lookup(k, "Technology", "Technology", "Technology", show="TechID"),
                     lookup(k, "RelatedApplication", "Related Application", "Applications", show="AppID", multi=True),
                     lookup(k, "Vendor", "Vendor", "RefVendors", required=True),
                     choice(k, "LicenseModel", "License Model", "LicenseModel"),
                     number(k, "Quantity", "Quantity"),
                     date(k, "StartDate", "Start Date", required=True),
                     date(k, "ExpiryDate", "Expiry Date", required=True, indexed=True),
                     number(k, "NoticePeriodDays", "Notice Period (days)", required=True, default=90),
                     calc,
                     boolean(k, "AutoRenew", "Auto Renew"),
                     text(k, "ContractRef", "Contract Ref (PO / contract no.)"),
                     person(k, "LicenseOwner", "License Owner", required=True),
                     person(k, "RenewalOwner", "Renewal Owner", required=True),
                     choice(k, "RenewalStatus", "Renewal Status", "RenewalStatus", required=True, default="Active"),
                     choice(k, "ExpiryBand", "Expiry Band", "ExpiryBand", default="Healthy", hide=True),
                     lookup(k, "RenewedBy", "Renewed By", "Licenses", show="LicenseID"),
                     number(k, "Completeness", "Record Completeness %", hide=True, mx="100"),
                     note(k, "Remarks", "Remarks")],
          "views": [view("Expiring within 90 days", licF, q(AND(dop("Leq", "ExpiryDate", 90), openR), "ExpiryDate"), default=True),
                    view("Notice deadline within 60 days", licF, q(AND(dop("Leq", "NoticeDeadline", 60), dop("Geq", "NoticeDeadline", 0), openR), "NoticeDeadline")),
                    view("My Renewals", licF, q(OR(me("RenewalOwner"), me("LicenseOwner")), "ExpiryDate")),
                    view("Expired", licF, q(AND(dop("Lt", "ExpiryDate", 0), openR), "ExpiryDate"))],
          "formatters": [
              {"field": "ExpiryBand", "json": formatter([("Expired", "sp-field-severity--blocked"), ("≤7", "sp-field-severity--severeWarning"),
                                                          ("≤30", "sp-field-severity--warning"), ("≤60", "sp-field-severity--low"),
                                                          ("≤90", "sp-field-severity--low"), ("Healthy", "sp-field-severity--good")])},
              {"field": "RenewalStatus", "json": formatter([("Expired", "sp-field-severity--blocked"), ("Renewal Planning", "sp-field-severity--warning"),
                                                             ("Renewal In Progress", "sp-field-severity--low"), ("Renewed", "sp-field-severity--good"),
                                                             ("Active", "sp-field-severity--good")])}]})
k = "AppTechMap"
L.append({"key": k, "title": "App-Technology Map", "template": 100, "quickLaunch": True,
          "titleField": {"title": "Map Key", "required": False, "indexed": True, "hideOnForms": True},
          "fields": [lookup(k, "Application", "Application", "Applications", show="AppID", required=True),
                     lookup(k, "Technology", "Technology", "Technology", show="TechID", required=True),
                     choice(k, "Environment", "Environment", "Environment", multi=True),
                     text(k, "UsageNote", "Usage Note")]})
k = "LicenseFinancials"
L.append({"key": k, "title": "License_Financials", "template": 100, "quickLaunch": False, "optional": "CostOptionA",
          "titleField": {"title": "License ID", "required": True, "unique": True},
          "fields": [field(k, "AnnualCost", "Annual Cost (THB)", "Currency", attrs={"LCID": "1054", "Decimals": "2"}),
                     url(k, "ContractDoc", "Contract Document"), note(k, "Remarks", "Remarks")]})
L.append({"key": "RegistryBackups", "title": "Registry Backups", "template": 101, "quickLaunch": False, "fields": []})

for l in L:
    l.setdefault("views", []); l.setdefault("formatters", [])
    l["entityTypeName"] = l["key"] if l["template"] == 101 else l["key"] + "List"

config = [
 ("ExpiryThresholds", "90,60,30,7", "Days before expiry at which F1 notifies. Bands in ExpiryBand must match."),
 ("NoticeBufferDays", "30", "Days before NoticeDeadline at which the NOTICE alert is sent."),
 ("EoSThresholdsDays", "180,90", "End-of-support warning windows used by F5 and F6."),
 ("EscalationDL", "{{EscalationDL}}", "CC for 7-day and expired notifications, and overdue reviews."),
 ("AlertsTeamId", "<team-id>", "Teams team ID of the CCoE Registry Alerts channel."),
 ("AlertsChannelId", "<channel-id>", "Teams channel ID of the CCoE Registry Alerts channel."),
 ("NotifyMode", "Test", "Test = all messages go to TestRecipient only. Live = real recipients."),
 ("TestRecipient", "{{TestRecipient}}", "Recipient for every message while NotifyMode = Test."),
 ("SiteUrl", "{{SiteUrl}}", "Registry site URL, used to build item links in messages."),
 ("LastAppNo", "0", "Highest APP-### number used. F4 increments. Set after import."),
 ("LastTechNo", "0", "Highest TEC-### number used. F4 increments. Set after import."),
 ("LastLicenseNo", "0", "Highest LIC-### number used. F4 increments. Set after import."),
]
out = {"version": "0.2", "generatedFrom": "tools/build_definition.py",
       "lists": L, "config": [{"key": a, "value": b, "description": c} for a, b, c in config]}
p = HERE.parent / "registry-definition.json"
p.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
print("wrote", p, "lists", len(L), "fields", sum(len(l["fields"]) for l in L), "views", sum(len(l["views"]) for l in L))
