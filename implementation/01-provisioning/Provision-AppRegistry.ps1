<#
.SYNOPSIS
    Provisions the SCBX Application & Technology Registry on an existing SharePoint Online site.

.DESCRIPTION
    Implements design v0.2 sections 5 (data model), 6 (views, formatting), and 8 (security):
      - Site regional settings (Bangkok time zone)
      - Lists: Ref_Units, Ref_Vendors, Config, Notification_Log, Applications, Technology,
        Licenses & Contracts, App-Technology Map, License_Financials (Option A), Registry Backups library
      - All columns, with internal names exactly as in the design
      - Versioning (500 major versions), unique and indexed ID columns
      - 11 list views (the Licenses Calendar view is created by hand, see README)
      - JSON column formatting for ExpiryBand, Criticality, RenewalStatus
      - "Contribute without delete" permission level and Entra ID group permissions
      - Config seed values

    The script is idempotent: lists, fields, views, and config keys that already exist are skipped.
    Run it against a TEST site first.

.REQUIREMENTS
    - PowerShell 7.2 or later
    - PnP.PowerShell 2.x or later   (Install-Module PnP.PowerShell -Scope CurrentUser)
    - An Entra ID app registration for PnP PowerShell in your tenant (ClientId). See README.md.
    - Site Owner on the target site (Site Collection Admin recommended, needed for permission steps)

.EXAMPLE
    ./Provision-AppRegistry.ps1 -SiteUrl https://scbx.sharepoint.com/sites/SCBX-AppRegistry-Test `
        -ClientId 00000000-0000-0000-0000-000000000000 `
        -ServiceAccountUpn svc-appregistry@scbx.com `
        -AdminsGroupId <objectId> -ContributorsGroupId <objectId> -ReadersGroupId <objectId> -FinanceGroupId <objectId> `
        -EscalationDL ccoe-escalation@scbx.com -TestRecipient ccoe-registry@scbx.com
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $SiteUrl,
    [Parameter(Mandatory)] [string] $ClientId,
    [string] $ServiceAccountUpn,
    [string] $AdminsGroupId,
    [string] $ContributorsGroupId,
    [string] $ReadersGroupId,
    [string] $FinanceGroupId,
    [string] $EscalationDL = 'ccoe-escalation@example.com',
    [string] $TestRecipient = 'ccoe-registry@example.com',
    [string] $AlertsTeamId = '<team-id>',
    [string] $AlertsChannelId = '<channel-id>',
    # Option A (default) creates License_Financials. Option B skips it (design 8.3, decision O4).
    [ValidateSet('A', 'B')] [string] $CostOption = 'A',
    # Skip all permission changes (useful for a first dry run on a personal test site).
    [switch] $SkipPermissions
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# ----------------------------------------------------------------------------------------------
# Connection
# ----------------------------------------------------------------------------------------------
Write-Host "Connecting to $SiteUrl ..." -ForegroundColor Cyan
Connect-PnPOnline -Url $SiteUrl -Interactive -ClientId $ClientId
$web = Get-PnPWeb -Includes ServerRelativeUrl
$webRel = $web.ServerRelativeUrl.TrimEnd('/')

# ----------------------------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------------------------
function Write-Step([string] $text) { Write-Host "==> $text" -ForegroundColor Green }

function ConvertTo-XmlText([string] $s) { [System.Security.SecurityElement]::Escape($s) }

# Some PnP "Get-" cmdlets raise terminating errors when the object does not exist, which
# -ErrorAction SilentlyContinue does not suppress. Try-Get wraps them and returns $null instead.
function Try-Get([scriptblock] $block) {
    try { & $block } catch { $null }
}

function Get-ListByUrl([string] $url) {
    Try-Get { Get-PnPList -Identity "$webRel/$url" -ErrorAction Stop }
}

function Ensure-List {
    param([string] $Title, [string] $Url, [string] $Template = 'GenericList', [switch] $Hidden)
    $list = Get-ListByUrl $Url
    if (-not $list) {
        Write-Host "    + list $Title ($Url)"
        $list = New-PnPList -Title $Title -Url $Url -Template $Template -OnQuickLaunch:(-not $Hidden)
    } else {
        Write-Host "    = list $Title exists"
    }
    Set-PnPList -Identity $list -EnableVersioning $true -MajorVersions 500 | Out-Null
    return (Get-ListByUrl $Url)
}

function Test-Field($list, [string] $internalName) {
    $null -ne (Try-Get { Get-PnPField -List $list -Identity $internalName -ErrorAction Stop })
}

# Builds field schema XML. $Attrs: hashtable of extra attributes. $Inner: inner XML (choices, formula).
function Ensure-Field {
    param(
        $List,
        [string] $Name,
        [string] $DisplayName,
        [string] $Type,
        [switch] $Required,
        [switch] $Unique,
        [switch] $Indexed,
        [switch] $HideOnForms,
        [hashtable] $Attrs = @{},
        [string] $Inner = ''
    )
    if (Test-Field $List $Name) { Write-Host "      = $Name"; return }
    $a = [ordered]@{
        ID          = "{$([guid]::NewGuid())}"
        Type        = $Type
        Name        = $Name
        StaticName  = $Name
        DisplayName = $DisplayName
        Required    = if ($Required) { 'TRUE' } else { 'FALSE' }
    }
    if ($Unique)  { $a['EnforceUniqueValues'] = 'TRUE'; $a['Indexed'] = 'TRUE' }
    elseif ($Indexed) { $a['Indexed'] = 'TRUE' }
    if ($HideOnForms) { $a['ShowInNewForm'] = 'FALSE'; $a['ShowInEditForm'] = 'FALSE' }
    foreach ($k in $Attrs.Keys) { $a[$k] = $Attrs[$k] }
    $attrText = ($a.GetEnumerator() | ForEach-Object { "$($_.Key)=`"$(ConvertTo-XmlText ([string]$_.Value))`"" }) -join ' '
    $xml = "<Field $attrText>$Inner</Field>"
    Write-Host "      + $Name ($Type)"
    Add-PnPFieldFromXml -List $List -FieldXml $xml | Out-Null
}

function Get-ChoicesXml([string[]] $choices, [string] $default) {
    $c = ($choices | ForEach-Object { "<CHOICE>$(ConvertTo-XmlText $_)</CHOICE>" }) -join ''
    $d = if ($default) { "<Default>$(ConvertTo-XmlText $default)</Default>" } else { '' }
    "<CHOICES>$c</CHOICES>$d"
}

function Ensure-Choice {
    param($List, [string] $Name, [string] $DisplayName, [string[]] $Choices, [string] $Default,
          [switch] $Required, [switch] $Multi, [switch] $FillIn, [switch] $HideOnForms)
    $attrs = @{ Format = 'Dropdown'; FillInChoice = if ($FillIn) { 'TRUE' } else { 'FALSE' } }
    $type = if ($Multi) { 'MultiChoice' } else { 'Choice' }
    if ($Multi) { $attrs.Remove('Format') }
    Ensure-Field -List $List -Name $Name -DisplayName $DisplayName -Type $type -Required:$Required `
        -HideOnForms:$HideOnForms -Attrs $attrs -Inner (Get-ChoicesXml $Choices $Default)
}

function Ensure-Date {
    param($List, [string] $Name, [string] $DisplayName, [switch] $Required, [switch] $Indexed, [switch] $HideOnForms)
    Ensure-Field -List $List -Name $Name -DisplayName $DisplayName -Type 'DateTime' -Required:$Required `
        -Indexed:$Indexed -HideOnForms:$HideOnForms -Attrs @{ Format = 'DateOnly' }
}

function Ensure-Person {
    param($List, [string] $Name, [string] $DisplayName, [switch] $Required, [switch] $AllowGroups)
    $mode = if ($AllowGroups) { 'PeopleAndGroups' } else { 'PeopleOnly' }
    Ensure-Field -List $List -Name $Name -DisplayName $DisplayName -Type 'User' -Required:$Required `
        -Attrs @{ UserSelectionMode = $mode; UserSelectionScope = '0'; ShowField = 'ImnName' }
}

function Ensure-Lookup {
    param($List, [string] $Name, [string] $DisplayName, $TargetList, [string] $ShowField = 'Title',
          [switch] $Required, [switch] $Multi)
    $attrs = @{ List = "{$($TargetList.Id)}"; ShowField = $ShowField }
    $type = 'Lookup'
    if ($Multi) { $type = 'LookupMulti'; $attrs['Mult'] = 'TRUE' }
    Ensure-Field -List $List -Name $Name -DisplayName $DisplayName -Type $type -Required:$Required -Attrs $attrs
}

function Ensure-Bool {
    param($List, [string] $Name, [string] $DisplayName, [int] $Default = 0, [switch] $HideOnForms)
    Ensure-Field -List $List -Name $Name -DisplayName $DisplayName -Type 'Boolean' -HideOnForms:$HideOnForms `
        -Inner "<Default>$Default</Default>"
}

function Set-TitleField {
    param($List, [string] $DisplayName, [bool] $Required = $true, [switch] $Unique, [switch] $HideOnForms)
    Set-PnPField -List $List -Identity 'Title' -Values @{ Title = $DisplayName; Required = $Required } | Out-Null
    if ($Unique) {
        Set-PnPField -List $List -Identity 'Title' -Values @{ Indexed = $true } | Out-Null
        Set-PnPField -List $List -Identity 'Title' -Values @{ EnforceUniqueValues = $true } | Out-Null
    }
    if ($HideOnForms) {
        $f = Get-PnPField -List $List -Identity 'Title'
        $f.SetShowInNewForm($false); $f.SetShowInEditForm($false); $f.Update()
        Invoke-PnPQuery
    }
}

# CAML helpers -------------------------------------------------------------------------------
function C-Eq ($f, $type, $v)  { "<Eq><FieldRef Name='$f'/><Value Type='$type'>$(ConvertTo-XmlText $v)</Value></Eq>" }
function C-Neq($f, $type, $v)  { "<Neq><FieldRef Name='$f'/><Value Type='$type'>$(ConvertTo-XmlText $v)</Value></Neq>" }
function C-IsNull($f)          { "<IsNull><FieldRef Name='$f'/></IsNull>" }
function C-Me($f)              { "<Eq><FieldRef Name='$f' LookupId='TRUE'/><Value Type='Integer'><UserID Type='Integer'/></Value></Eq>" }
function C-DateOp($op, $f, [int] $offset) {
    "<$op><FieldRef Name='$f'/><Value Type='DateTime'><Today OffsetDays='$offset'/></Value></$op>"
}
function C-And { param([string[]] $c) Join-Caml 'And' $c }
function C-Or  { param([string[]] $c) Join-Caml 'Or'  $c }
function Join-Caml([string] $op, [string[]] $c) {
    if ($c.Count -eq 1) { return $c[0] }
    $acc = "<$op>$($c[0])$($c[1])</$op>"
    for ($i = 2; $i -lt $c.Count; $i++) { $acc = "<$op>$acc$($c[$i])</$op>" }
    return $acc
}
function C-Query([string] $where, [string] $orderField, [bool] $asc = $true) {
    $o = if ($orderField) { "<OrderBy><FieldRef Name='$orderField' Ascending='$($asc.ToString().ToUpper())'/></OrderBy>" } else { '' }
    $w = if ($where) { "<Where>$where</Where>" } else { '' }
    "$o$w"
}

function Ensure-View {
    param($List, [string] $Title, [string[]] $Fields, [string] $Query, [switch] $Default)
    $existing = Try-Get { Get-PnPView -List $List -Identity $Title -ErrorAction Stop }
    if ($existing) { Write-Host "      = view $Title"; return }
    Write-Host "      + view $Title"
    Add-PnPView -List $List -Title $Title -Fields $Fields -Query $Query -RowLimit 100 -Paged `
        -SetAsDefault:$Default | Out-Null
}

function Set-Formatter($List, [string] $field, [string] $file) {
    $json = Get-Content -Raw -Path (Join-Path $PSScriptRoot "formatting/$file")
    Set-PnPField -List $List -Identity $field -Values @{ CustomFormatter = $json } | Out-Null
}

# ----------------------------------------------------------------------------------------------
# Choice values (design Appendix B). Placeholders marked TBC must be confirmed before go-live.
# ----------------------------------------------------------------------------------------------
$Choice = @{
    Criticality        = @('Critical', 'High', 'Medium', 'Low')
    Lifecycle          = @('Planned', 'In Development', 'Production', 'Retiring', 'Retired')
    HostingModel       = @('Azure', 'AWS', 'GCP', 'On-Premises', 'SaaS', 'Hybrid')
    DataClassification = @('Public', 'Internal', 'Confidential', 'Restricted')   # TBC: SCBX standard (O3)
    SupportGroup       = @('SCBX Support - Applications', 'SCBX Support - Infrastructure', 'Vendor Managed') # TBC: JSM queues
    DRAvailable        = @('Yes', 'No', 'Partial', 'N/A')
    ConsumingEntities  = @('SCBX')                                               # fill-in allowed for subsidiaries
    TechType           = @('Operating System', 'Database', 'Middleware', 'Security', 'Monitoring', 'Network Appliance',
                           'SaaS', 'PaaS Service', 'Library-Framework', 'Other')
    Standard           = @('Approved', 'Tolerated', 'Deprecated', 'Prohibited')
    ItemType           = @('Software License', 'SaaS Subscription', 'Support & Maintenance', 'SSL-TLS Certificate',
                           'Domain', 'Hardware Warranty', 'Cloud Commitment', 'Other')
    LicenseModel       = @('Perpetual', 'Subscription', 'Per-core', 'Per-user', 'Enterprise', 'Other')
    RenewalStatus      = @('Active', 'Renewal Planning', 'Renewal In Progress', 'Renewed', 'Will Not Renew', 'Expired')
    ExpiryBand         = @('Healthy', '≤90', '≤60', '≤30', '≤7', 'Expired')
    Environment        = @('Prod', 'Non-Prod', 'DR')
    LogItemType        = @('License', 'Application', 'Technology')
}

# ----------------------------------------------------------------------------------------------
# 1. Site regional settings
# ----------------------------------------------------------------------------------------------
Write-Step 'Site time zone: (UTC+07:00) Bangkok, Hanoi, Jakarta'
try {
    $w = Get-PnPWeb -Includes RegionalSettings.TimeZones
    $tz = $w.RegionalSettings.TimeZones | Where-Object { $_.Description -like '*Bangkok*' } | Select-Object -First 1
    if (-not $tz) { throw 'Bangkok time zone not found' }
    $w.RegionalSettings.TimeZone = $tz
    $w.Update()
    Invoke-PnPQuery
} catch {
    Write-Warning "Could not set the time zone ($_). Set it in Site settings > Regional settings > (UTC+07:00) Bangkok."
}

# ----------------------------------------------------------------------------------------------
# 2. Reference and support lists
# ----------------------------------------------------------------------------------------------
Write-Step 'Reference lists'
$units = Ensure-List -Title 'Ref_Units' -Url 'Lists/RefUnits'
Set-TitleField -List $units -DisplayName 'Unit Name' -Unique
Ensure-Person -List $units -Name 'UnitHead' -DisplayName 'Unit Head'

$vendors = Ensure-List -Title 'Ref_Vendors' -Url 'Lists/RefVendors'
Set-TitleField -List $vendors -DisplayName 'Vendor Name' -Unique
Ensure-Field -List $vendors -Name 'AccountManager' -DisplayName 'Account Manager' -Type 'Text'
Ensure-Field -List $vendors -Name 'SupportContact' -DisplayName 'Support Contact' -Type 'Text'
Ensure-Field -List $vendors -Name 'Remarks' -DisplayName 'Remarks' -Type 'Note' -Attrs @{ NumLines = '4'; RichText = 'FALSE' }

Write-Step 'Config list'
$config = Ensure-List -Title 'Config' -Url 'Lists/Config'
Set-TitleField -List $config -DisplayName 'Key' -Unique
Ensure-Field -List $config -Name 'ConfigValue' -DisplayName 'Value' -Type 'Note' -Attrs @{ NumLines = '3'; RichText = 'FALSE' }
Ensure-Field -List $config -Name 'ConfigDescription' -DisplayName 'Description' -Type 'Note' -Attrs @{ NumLines = '3'; RichText = 'FALSE' }

Write-Step 'Notification_Log list'
$log = Ensure-List -Title 'Notification_Log' -Url 'Lists/NotificationLog'
Set-TitleField -List $log -DisplayName 'Summary' -Required $false
Ensure-Field  -List $log -Name 'LogKey' -DisplayName 'Log Key' -Type 'Text' -Required -Unique -Attrs @{ MaxLength = '120' }
Ensure-Field  -List $log -Name 'ItemID' -DisplayName 'Item ID' -Type 'Text' -Indexed
Ensure-Choice -List $log -Name 'LogItemType' -DisplayName 'Item Type' -Choices $Choice.LogItemType
Ensure-Field  -List $log -Name 'Threshold' -DisplayName 'Threshold' -Type 'Text'
Ensure-Field  -List $log -Name 'Recipients' -DisplayName 'Recipients' -Type 'Note' -Attrs @{ NumLines = '3'; RichText = 'FALSE' }
Ensure-Field  -List $log -Name 'SentOn' -DisplayName 'Sent On' -Type 'DateTime' -Attrs @{ Format = 'DateTime' }
Ensure-Field  -List $log -Name 'FlowRunID' -DisplayName 'Flow Run ID' -Type 'Text'

# ----------------------------------------------------------------------------------------------
# 3. Technology
# ----------------------------------------------------------------------------------------------
Write-Step 'Technology list'
$tech = Ensure-List -Title 'Technology' -Url 'Lists/Technology'
Set-TitleField -List $tech -DisplayName 'Product Name'
Ensure-Field  -List $tech -Name 'TechID' -DisplayName 'Tech ID' -Type 'Text' -Unique -Attrs @{ MaxLength = '20' }
Ensure-Lookup -List $tech -Name 'Vendor' -DisplayName 'Vendor' -TargetList $vendors -Required
Ensure-Choice -List $tech -Name 'TechType' -DisplayName 'Tech Type' -Choices $Choice.TechType -Required
Ensure-Field  -List $tech -Name 'Version' -DisplayName 'Version' -Type 'Text'
Ensure-Date   -List $tech -Name 'EndOfSupportDate' -DisplayName 'End of Support Date'
Ensure-Person -List $tech -Name 'TechOwner' -DisplayName 'Tech Owner' -Required -AllowGroups
Ensure-Choice -List $tech -Name 'Standard' -DisplayName 'Standard' -Choices $Choice.Standard
Ensure-Field  -List $tech -Name 'Completeness' -DisplayName 'Record Completeness %' -Type 'Number' -HideOnForms -Attrs @{ Min = '0'; Max = '100'; Decimals = '0' }
Ensure-Bool   -List $tech -Name 'OwnerIssue' -DisplayName 'Owner Issue' -HideOnForms
Ensure-Field  -List $tech -Name 'Remarks' -DisplayName 'Remarks' -Type 'Note' -Attrs @{ NumLines = '4'; RichText = 'FALSE' }

# ----------------------------------------------------------------------------------------------
# 4. Applications
# ----------------------------------------------------------------------------------------------
Write-Step 'Applications list'
$apps = Ensure-List -Title 'Applications' -Url 'Lists/Applications'
Set-TitleField -List $apps -DisplayName 'Application Name'
Ensure-Field  -List $apps -Name 'AppID' -DisplayName 'App ID' -Type 'Text' -Unique -Attrs @{ MaxLength = '20' }
Ensure-Field  -List $apps -Name 'Description' -DisplayName 'Description' -Type 'Note' -Required -Attrs @{ NumLines = '4'; RichText = 'FALSE' }
Ensure-Person -List $apps -Name 'BusinessOwner' -DisplayName 'Business Owner' -Required
Ensure-Person -List $apps -Name 'TechnicalOwner' -DisplayName 'Technical Owner' -Required
Ensure-Choice -List $apps -Name 'SupportGroup' -DisplayName 'Support Group' -Choices $Choice.SupportGroup -Required -FillIn
Ensure-Lookup -List $apps -Name 'OwningUnit' -DisplayName 'Owning SCBX Unit' -TargetList $units -Required
Ensure-Choice -List $apps -Name 'Criticality' -DisplayName 'Business Criticality' -Choices $Choice.Criticality -Required
Ensure-Bool   -List $apps -Name 'CriticalityConfirmed' -DisplayName 'Criticality Confirmed'
Ensure-Choice -List $apps -Name 'Lifecycle' -DisplayName 'Lifecycle Status' -Choices $Choice.Lifecycle -Required
Ensure-Choice -List $apps -Name 'HostingModel' -DisplayName 'Hosting Model' -Choices $Choice.HostingModel -Required
Ensure-Field  -List $apps -Name 'CloudAccountRef' -DisplayName 'Subscription / Account / Project' -Type 'Text'
Ensure-Choice -List $apps -Name 'DataClassification' -DisplayName 'Data Classification' -Choices $Choice.DataClassification -Required
Ensure-Bool   -List $apps -Name 'InternetFacing' -DisplayName 'Internet Facing'
Ensure-Field  -List $apps -Name 'RTO' -DisplayName 'RTO (hours)' -Type 'Number' -Attrs @{ Min = '0'; Decimals = '1' }
Ensure-Field  -List $apps -Name 'RPO' -DisplayName 'RPO (hours)' -Type 'Number' -Attrs @{ Min = '0'; Decimals = '1' }
Ensure-Choice -List $apps -Name 'DRAvailable' -DisplayName 'DR in Place' -Choices $Choice.DRAvailable
Ensure-Choice -List $apps -Name 'ConsumingEntities' -DisplayName 'Consuming Entities' -Choices $Choice.ConsumingEntities -Multi -FillIn
Ensure-Field  -List $apps -Name 'RepoURL' -DisplayName 'Source Repository' -Type 'URL' -Attrs @{ Format = 'Hyperlink' }
Ensure-Field  -List $apps -Name 'DocURL' -DisplayName 'Architecture Doc' -Type 'URL' -Attrs @{ Format = 'Hyperlink' }
Ensure-Date   -List $apps -Name 'GoLiveDate' -DisplayName 'Go-Live Date'
Ensure-Date   -List $apps -Name 'RetirementDate' -DisplayName 'Planned Retirement'
Ensure-Date   -List $apps -Name 'LastReviewDate' -DisplayName 'Last Reviewed' -Required
Ensure-Date   -List $apps -Name 'NextReviewDate' -DisplayName 'Next Review Due' -Indexed -HideOnForms
Ensure-Field  -List $apps -Name 'Completeness' -DisplayName 'Record Completeness %' -Type 'Number' -HideOnForms -Attrs @{ Min = '0'; Max = '100'; Decimals = '0' }
Ensure-Bool   -List $apps -Name 'OwnerIssue' -DisplayName 'Owner Issue' -HideOnForms
Ensure-Field  -List $apps -Name 'OwnerIssueNote' -DisplayName 'Owner Issue Detail' -Type 'Text' -HideOnForms
Ensure-Field  -List $apps -Name 'Remarks' -DisplayName 'Remarks' -Type 'Note' -Attrs @{ NumLines = '4'; RichText = 'FALSE' }

# ----------------------------------------------------------------------------------------------
# 5. Licenses & Contracts
# ----------------------------------------------------------------------------------------------
Write-Step 'Licenses & Contracts list'
$lic = Ensure-List -Title 'Licenses & Contracts' -Url 'Lists/Licenses'
Set-TitleField -List $lic -DisplayName 'Title'
Ensure-Field  -List $lic -Name 'LicenseID' -DisplayName 'License ID' -Type 'Text' -Unique -Attrs @{ MaxLength = '20' }
Ensure-Choice -List $lic -Name 'ItemType' -DisplayName 'Item Type' -Choices $Choice.ItemType -Required
Ensure-Lookup -List $lic -Name 'Technology' -DisplayName 'Technology' -TargetList $tech -ShowField 'TechID'
Ensure-Lookup -List $lic -Name 'RelatedApplication' -DisplayName 'Related Application' -TargetList $apps -ShowField 'AppID' -Multi
Ensure-Lookup -List $lic -Name 'Vendor' -DisplayName 'Vendor' -TargetList $vendors -Required
Ensure-Choice -List $lic -Name 'LicenseModel' -DisplayName 'License Model' -Choices $Choice.LicenseModel
Ensure-Field  -List $lic -Name 'Quantity' -DisplayName 'Quantity' -Type 'Number' -Attrs @{ Min = '0'; Decimals = '0' }
Ensure-Date   -List $lic -Name 'StartDate' -DisplayName 'Start Date' -Required
Ensure-Date   -List $lic -Name 'ExpiryDate' -DisplayName 'Expiry Date' -Required -Indexed
Ensure-Field  -List $lic -Name 'NoticePeriodDays' -DisplayName 'Notice Period (days)' -Type 'Number' -Required `
    -Attrs @{ Min = '0'; Decimals = '0' } -Inner '<Default>90</Default>'
if (-not (Test-Field $lic 'NoticeDeadline')) {
    Write-Host '      + NoticeDeadline (Calculated)'
    $calc = @"
<Field ID="{$([guid]::NewGuid())}" Type="Calculated" Name="NoticeDeadline" StaticName="NoticeDeadline" DisplayName="Notice Deadline" ResultType="DateTime" Format="DateOnly" ReadOnly="TRUE">
  <Formula>=[Expiry Date]-[Notice Period (days)]</Formula>
  <FieldRefs><FieldRef Name="ExpiryDate"/><FieldRef Name="NoticePeriodDays"/></FieldRefs>
</Field>
"@
    Add-PnPFieldFromXml -List $lic -FieldXml $calc | Out-Null
}
Ensure-Bool   -List $lic -Name 'AutoRenew' -DisplayName 'Auto Renew'
Ensure-Field  -List $lic -Name 'ContractRef' -DisplayName 'Contract Ref (PO / contract no.)' -Type 'Text'
Ensure-Person -List $lic -Name 'LicenseOwner' -DisplayName 'License Owner' -Required
Ensure-Person -List $lic -Name 'RenewalOwner' -DisplayName 'Renewal Owner' -Required
Ensure-Choice -List $lic -Name 'RenewalStatus' -DisplayName 'Renewal Status' -Choices $Choice.RenewalStatus -Default 'Active' -Required
Ensure-Choice -List $lic -Name 'ExpiryBand' -DisplayName 'Expiry Band' -Choices $Choice.ExpiryBand -Default 'Healthy' -HideOnForms
Ensure-Lookup -List $lic -Name 'RenewedBy' -DisplayName 'Renewed By' -TargetList $lic -ShowField 'LicenseID'
Ensure-Field  -List $lic -Name 'Completeness' -DisplayName 'Record Completeness %' -Type 'Number' -HideOnForms -Attrs @{ Min = '0'; Max = '100'; Decimals = '0' }
Ensure-Field  -List $lic -Name 'Remarks' -DisplayName 'Remarks' -Type 'Note' -Attrs @{ NumLines = '4'; RichText = 'FALSE' }

# ----------------------------------------------------------------------------------------------
# 6. App-Technology Map
# ----------------------------------------------------------------------------------------------
Write-Step 'App-Technology Map list'
$map = Ensure-List -Title 'App-Technology Map' -Url 'Lists/AppTechMap'
# Title is set by flow F4 to {AppID}-{TechID}. Not required, hidden on forms, indexed.
# Uniqueness is enforced by F4 (duplicate rows are removed), not by the column, so that two rows
# saved before F4 runs do not collide on a blank title.
Set-TitleField -List $map -DisplayName 'Map Key' -Required $false -HideOnForms
Set-PnPField -List $map -Identity 'Title' -Values @{ Indexed = $true } | Out-Null
Ensure-Lookup -List $map -Name 'Application' -DisplayName 'Application' -TargetList $apps -ShowField 'AppID' -Required
Ensure-Lookup -List $map -Name 'Technology' -DisplayName 'Technology' -TargetList $tech -ShowField 'TechID' -Required
Ensure-Choice -List $map -Name 'Environment' -DisplayName 'Environment' -Choices $Choice.Environment -Multi
Ensure-Field  -List $map -Name 'UsageNote' -DisplayName 'Usage Note' -Type 'Text'

# ----------------------------------------------------------------------------------------------
# 7. License_Financials (Option A) and backup library
# ----------------------------------------------------------------------------------------------
$fin = $null
if ($CostOption -eq 'A') {
    Write-Step 'License_Financials list (restricted)'
    $fin = Ensure-List -Title 'License_Financials' -Url 'Lists/LicenseFinancials' -Hidden
    Set-TitleField -List $fin -DisplayName 'License ID' -Unique
    Ensure-Field -List $fin -Name 'AnnualCost' -DisplayName 'Annual Cost (THB)' -Type 'Currency' -Attrs @{ LCID = '1054'; Decimals = '2' }
    Ensure-Field -List $fin -Name 'ContractDoc' -DisplayName 'Contract Document' -Type 'URL' -Attrs @{ Format = 'Hyperlink' }
    Ensure-Field -List $fin -Name 'Remarks' -DisplayName 'Remarks' -Type 'Note' -Attrs @{ NumLines = '4'; RichText = 'FALSE' }
}

Write-Step 'Registry Backups library (restricted)'
$backup = Get-ListByUrl 'RegistryBackups'
if (-not $backup) { $backup = New-PnPList -Title 'Registry Backups' -Url 'RegistryBackups' -Template DocumentLibrary }

# ----------------------------------------------------------------------------------------------
# 8. Views (design 6.1). Max 8 lookup/person columns per view.
# ----------------------------------------------------------------------------------------------
Write-Step 'Views'
$notRetired   = C-Neq 'Lifecycle' 'Choice' 'Retired'
$openRenewal  = C-And @((C-Neq 'RenewalStatus' 'Choice' 'Renewed'), (C-Neq 'RenewalStatus' 'Choice' 'Will Not Renew'))
$appFields    = @('AppID', 'LinkTitle', 'BusinessOwner', 'TechnicalOwner', 'OwningUnit', 'Criticality', 'Lifecycle', 'HostingModel', 'NextReviewDate', 'Completeness')
$licFields    = @('LicenseID', 'LinkTitle', 'ItemType', 'Technology', 'Vendor', 'ExpiryDate', 'NoticeDeadline', 'RenewalOwner', 'RenewalStatus', 'ExpiryBand')

Ensure-View -List $apps -Title 'All Active' -Default -Fields $appFields -Query (C-Query $notRetired 'AppID')
Ensure-View -List $apps -Title 'My Applications' -Fields $appFields -Query (C-Query (C-Or @((C-Me 'BusinessOwner'), (C-Me 'TechnicalOwner'))) 'AppID')
Ensure-View -List $apps -Title 'Review Overdue' -Fields $appFields -Query (C-Query (C-And @((C-DateOp 'Lt' 'NextReviewDate' 0), $notRetired)) 'NextReviewDate')
$noDr = C-Or @((C-Neq 'DRAvailable' 'Choice' 'Yes'), (C-IsNull 'DRAvailable'), (C-IsNull 'RTO'))
Ensure-View -List $apps -Title 'Critical without DR-RTO' -Fields @('AppID', 'LinkTitle', 'TechnicalOwner', 'Criticality', 'DRAvailable', 'RTO', 'RPO', 'Lifecycle') `
    -Query (C-Query (C-And @((C-Eq 'Criticality' 'Choice' 'Critical'), $noDr, $notRetired)) 'AppID')
Ensure-View -List $apps -Title 'Owner Issue' -Fields @('AppID', 'LinkTitle', 'BusinessOwner', 'TechnicalOwner', 'OwningUnit', 'OwnerIssueNote') `
    -Query (C-Query (C-Eq 'OwnerIssue' 'Boolean' '1') 'AppID')
$unconfirmed = C-Or @((C-Eq 'CriticalityConfirmed' 'Boolean' '0'), (C-IsNull 'CriticalityConfirmed'))
Ensure-View -List $apps -Title 'Criticality Unconfirmed' -Fields @('AppID', 'LinkTitle', 'BusinessOwner', 'OwningUnit', 'Criticality', 'CriticalityConfirmed') `
    -Query (C-Query (C-And @($unconfirmed, $notRetired)) 'AppID')

Ensure-View -List $lic -Title 'Expiring within 90 days' -Default -Fields $licFields `
    -Query (C-Query (C-And @((C-DateOp 'Leq' 'ExpiryDate' 90), $openRenewal)) 'ExpiryDate')
Ensure-View -List $lic -Title 'Notice deadline within 60 days' -Fields $licFields `
    -Query (C-Query (C-And @((C-DateOp 'Leq' 'NoticeDeadline' 60), (C-DateOp 'Geq' 'NoticeDeadline' 0), $openRenewal)) 'NoticeDeadline')
Ensure-View -List $lic -Title 'My Renewals' -Fields $licFields `
    -Query (C-Query (C-Or @((C-Me 'RenewalOwner'), (C-Me 'LicenseOwner'))) 'ExpiryDate')
Ensure-View -List $lic -Title 'Expired' -Fields $licFields `
    -Query (C-Query (C-And @((C-DateOp 'Lt' 'ExpiryDate' 0), $openRenewal)) 'ExpiryDate')

Ensure-View -List $tech -Title 'End of Support within 12 months' -Fields @('TechID', 'LinkTitle', 'Vendor', 'TechType', 'Version', 'EndOfSupportDate', 'TechOwner', 'Standard') `
    -Query (C-Query (C-DateOp 'Leq' 'EndOfSupportDate' 365) 'EndOfSupportDate')

# ----------------------------------------------------------------------------------------------
# 9. Column formatting (design 6.2)
# ----------------------------------------------------------------------------------------------
Write-Step 'Column formatting'
Set-Formatter $lic  'ExpiryBand'    'ExpiryBand.json'
Set-Formatter $lic  'RenewalStatus' 'RenewalStatus.json'
Set-Formatter $apps 'Criticality'   'Criticality.json'

# ----------------------------------------------------------------------------------------------
# 10. Config seed (design 5.6). Existing keys are not overwritten.
# ----------------------------------------------------------------------------------------------
Write-Step 'Config seed'
$seed = [ordered]@{
    ExpiryThresholds  = @('90,60,30,7', 'Days before expiry at which F1 notifies. Bands in ExpiryBand must match.')
    NoticeBufferDays  = @('30', 'Days before NoticeDeadline at which the NOTICE alert is sent.')
    EoSThresholdsDays = @('180,90', 'End-of-support warning windows used by F5 and F6.')
    EscalationDL      = @($EscalationDL, 'CC for 7-day and expired notifications, and overdue reviews.')
    AlertsTeamId      = @($AlertsTeamId, 'Teams team ID of the CCoE Registry Alerts channel.')
    AlertsChannelId   = @($AlertsChannelId, 'Teams channel ID of the CCoE Registry Alerts channel.')
    NotifyMode        = @('Test', 'Test = all messages go to TestRecipient only. Live = real recipients.')
    TestRecipient     = @($TestRecipient, 'Recipient for every message while NotifyMode = Test.')
    SiteUrl           = @($SiteUrl, 'Registry site URL, used to build item links in messages.')
    LastAppNo         = @('0', 'Highest APP-### number used. F4 increments. Set after import.')
    LastTechNo        = @('0', 'Highest TEC-### number used. F4 increments. Set after import.')
    LastLicenseNo     = @('0', 'Highest LIC-### number used. F4 increments. Set after import.')
}
$existingKeys = @(Get-PnPListItem -List $config -PageSize 500 | ForEach-Object { $_['Title'] })
foreach ($k in $seed.Keys) {
    if ($existingKeys -contains $k) { Write-Host "      = $k"; continue }
    Add-PnPListItem -List $config -Values @{ Title = $k; ConfigValue = $seed[$k][0]; ConfigDescription = $seed[$k][1] } | Out-Null
    Write-Host "      + $k"
}

# ----------------------------------------------------------------------------------------------
# 11. Permissions (design 8.1, 8.2)
# ----------------------------------------------------------------------------------------------
if ($SkipPermissions) {
    Write-Warning 'Permissions skipped (-SkipPermissions).'
} else {
    Write-Step 'Permission level: Contribute without delete'
    if (-not (Try-Get { Get-PnPRoleDefinition -Identity 'Contribute without delete' -ErrorAction Stop })) {
        Add-PnPRoleDefinition -RoleName 'Contribute without delete' -Clone 'Contribute' `
            -Exclude DeleteListItems, DeleteVersions `
            -Description 'Add and edit list items; cannot delete. Used for registry contributors.' | Out-Null
    }

    function Get-GroupLogin([string] $objectId) { "c:0t.c|tenant|$objectId" }
    $svc = if ($ServiceAccountUpn) { "i:0#.f|membership|$ServiceAccountUpn" } else { $null }

    Write-Step 'Site permissions'
    if ($AdminsGroupId)       { Set-PnPWebPermission -User (Get-GroupLogin $AdminsGroupId)       -AddRole 'Full Control' }
    if ($ContributorsGroupId) { Set-PnPWebPermission -User (Get-GroupLogin $ContributorsGroupId) -AddRole 'Contribute without delete' }
    if ($ReadersGroupId)      { Set-PnPWebPermission -User (Get-GroupLogin $ReadersGroupId)      -AddRole 'Read' }
    if ($FinanceGroupId)      { Set-PnPWebPermission -User (Get-GroupLogin $FinanceGroupId)      -AddRole 'Read' }
    if ($svc)                 { Set-PnPWebPermission -User $svc                                   -AddRole 'Contribute' }

    # $grants: array of @(login, role) pairs. Pairs with an empty login are skipped.
    # Run as Site Collection Admin: breaking inheritance without copying removes site owners' access.
    function Set-RestrictedList($listObj, [object[]] $grants) {
        Set-PnPList -Identity $listObj -BreakRoleInheritance -CopyRoleAssignments:$false -ClearSubscopes | Out-Null
        foreach ($g in $grants) {
            if ($g[0]) { Set-PnPListPermission -Identity $listObj -User $g[0] -AddRole $g[1] }
        }
    }

    Write-Step 'Restricted lists'
    $adminLogin = if ($AdminsGroupId) { Get-GroupLogin $AdminsGroupId } else { $null }
    $finLogin   = if ($FinanceGroupId) { Get-GroupLogin $FinanceGroupId } else { $null }
    if (-not $adminLogin) { Write-Warning 'AdminsGroupId not given: restricted lists will be visible to site collection admins only.' }

    # Notification_Log: written by the service account only; admins read.
    Set-RestrictedList $log    @(@($adminLogin, 'Read'), @($svc, 'Contribute'))
    # Registry Backups: written by the service account (F7); admins read.
    Set-RestrictedList $backup @(@($adminLogin, 'Read'), @($svc, 'Contribute'))
    # Config: admins edit; flows read and update counters.
    Set-RestrictedList $config @(@($adminLogin, 'Full Control'), @($svc, 'Contribute'))
    if ($fin) {
        # License_Financials: Finance edits; admins full control; service account reads (F7 backup).
        Set-RestrictedList $fin @(@($adminLogin, 'Full Control'), @($finLogin, 'Contribute'), @($svc, 'Read'))
    }
}

Write-Host ''
Write-Host 'Provisioning complete.' -ForegroundColor Cyan
Write-Host 'Manual steps remaining (see README.md): sensitivity label, external sharing, calendar view,'
Write-Host 'conditional form formulas, Teams tab.'
