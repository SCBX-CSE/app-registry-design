<#
.SYNOPSIS
    Validates and imports registry data from the collection template into the SharePoint lists.

.DESCRIPTION
    Reads AppRegistry_Data_Collection_Template.xlsx (needs the ImportExcel module) or a folder of CSV
    files named after the sheets (Units.csv, Vendors.csv, Applications.csv, Technology.csv,
    Licenses.csv, AppTechMap.csv, LicenseFinancials.csv).

    Steps:
      1. Validate every sheet offline: required fields, choice values, ID format, duplicates, references,
         dates, emails. Stops on any error. Use -ValidateOnly to stop here.
      2. Connect, check that every owner email resolves to a user.
      3. Import in order: Units -> Vendors -> Technology -> Applications -> Licenses -> Map -> Financials.
         Records whose ID already exists in the list are skipped (not updated).
      4. Assign IDs to rows without one, set Completeness and NextReviewDate (same rules as flow F4),
         and set the Config counters LastAppNo / LastTechNo / LastLicenseNo.

    Run the import BEFORE flow F4 is switched on, so F4 does not process every imported row.

.PARAMETER Replace
    Token replacement applied to every cell, e.g. @{ '{OWNER1}' = 'somchai@scbx.com' }. Used by test data.

.EXAMPLE
    ./Import-AppRegistryData.ps1 -DataPath ./AppRegistry_Data.xlsx -ValidateOnly

.EXAMPLE
    ./Import-AppRegistryData.ps1 -SiteUrl https://scbx.sharepoint.com/sites/SCBX-AppRegistry `
        -ClientId <client-id> -DataPath ./AppRegistry_Data.xlsx

.EXAMPLE
    # Test data with relative dates (TODAY+89) and placeholder owners
    ./Import-AppRegistryData.ps1 -SiteUrl <test-site> -ClientId <id> -DataPath ./test-data `
        -Replace @{ '{OWNER1}'='a@scbx.com'; '{OWNER2}'='b@scbx.com'; '{DISABLED_USER}'='leaver.test@scbx.com' }
#>
[CmdletBinding()]
param(
    [string] $SiteUrl,
    [string] $ClientId,
    [Parameter(Mandatory)] [string] $DataPath,
    [hashtable] $Replace = @{},
    [switch] $ValidateOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# ----------------------------------------------------------------------------------------------
# Reference data (must match Provision-AppRegistry.ps1 and design Appendix B)
# ----------------------------------------------------------------------------------------------
$Choice = @{
    Criticality        = @('Critical', 'High', 'Medium', 'Low')
    Lifecycle          = @('Planned', 'In Development', 'Production', 'Retiring', 'Retired')
    HostingModel       = @('Azure', 'AWS', 'GCP', 'On-Premises', 'SaaS', 'Hybrid')
    DRAvailable        = @('Yes', 'No', 'Partial', 'N/A')
    TechType           = @('Operating System', 'Database', 'Middleware', 'Security', 'Monitoring', 'Network Appliance',
                           'SaaS', 'PaaS Service', 'Library-Framework', 'Other')
    Standard           = @('Approved', 'Tolerated', 'Deprecated', 'Prohibited')
    ItemType           = @('Software License', 'SaaS Subscription', 'Support & Maintenance', 'SSL-TLS Certificate',
                           'Domain', 'Hardware Warranty', 'Cloud Commitment', 'Other')
    LicenseModel       = @('Perpetual', 'Subscription', 'Per-core', 'Per-user', 'Enterprise', 'Other')
    RenewalStatus      = @('Active', 'Renewal Planning', 'Renewal In Progress', 'Renewed', 'Will Not Renew', 'Expired')
    Environment        = @('Prod', 'Non-Prod', 'DR')
}
# SupportGroup, DataClassification, ConsumingEntities are fill-in or placeholder choices: not validated here.

$script:Errors = [System.Collections.Generic.List[string]]::new()
$script:Warnings = [System.Collections.Generic.List[string]]::new()
function Add-Err([string] $sheet, [int] $row, [string] $msg) { $script:Errors.Add("[$sheet row $row] $msg") }
function Add-Warn([string] $msg) { $script:Warnings.Add($msg) }

# ----------------------------------------------------------------------------------------------
# Date helpers (Bangkok "today", noon trick to avoid time zone date shifts)
# ----------------------------------------------------------------------------------------------
function Get-BangkokToday {
    $utc = [DateTime]::UtcNow
    foreach ($id in 'SE Asia Standard Time', 'Asia/Bangkok') {
        try { return [System.TimeZoneInfo]::ConvertTimeBySystemTimeZoneId($utc, $id).Date } catch { }
    }
    return $utc.AddHours(7).Date
}
$Today = Get-BangkokToday

function ConvertTo-RegistryDate($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [datetime]) { return $v.Date.AddHours(12) }
    if ($v -is [double] -or $v -is [int]) { return [DateTime]::FromOADate([double]$v).Date.AddHours(12) }
    $s = ([string]$v).Trim()
    if ($s -eq '') { return $null }
    if ($s -match '^TODAY\s*([+-]\s*\d+)?$') {
        $off = if ($Matches[1]) { [int]($Matches[1] -replace '\s', '') } else { 0 }
        return $Today.AddDays($off).AddHours(12)
    }
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($s, @('yyyy-MM-dd', 'yyyy-M-d', 'yyyy/MM/dd'), [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::None, [ref] $d)) {
        return $d.Date.AddHours(12)
    }
    throw "Invalid date '$s' (use yyyy-mm-dd)"
}

# ----------------------------------------------------------------------------------------------
# Reading data
# ----------------------------------------------------------------------------------------------
$isExcel = $DataPath -match '\.xlsx$'
if ($isExcel -and -not (Get-Module -ListAvailable -Name ImportExcel)) {
    throw 'Reading .xlsx needs the ImportExcel module (Install-Module ImportExcel -Scope CurrentUser), or save each sheet as CSV into a folder and pass the folder.'
}

function Read-Sheet([string] $name) {
    $rows = @()
    if ($isExcel) {
        $sheets = (Get-ExcelSheetInfo -Path $DataPath).Name
        if ($sheets -notcontains $name) { return @() }
        $rows = @(Import-Excel -Path $DataPath -WorksheetName $name)
    } else {
        $file = Join-Path $DataPath "$name.csv"
        if (-not (Test-Path $file)) { return @() }
        $rows = @(Import-Csv -Path $file -Encoding utf8)
    }
    # Drop fully empty rows; apply token replacement to strings
    $out = @()
    $i = 1
    foreach ($r in $rows) {
        $i++
        $hasValue = $false
        foreach ($p in $r.PSObject.Properties) {
            if ($p.Value -is [string]) {
                $val = $p.Value
                foreach ($k in $Replace.Keys) { $val = $val.Replace($k, [string]$Replace[$k]) }
                $p.Value = $val.Trim()
                if ($p.Value -ne '') { $hasValue = $true }
            } elseif ($null -ne $p.Value) { $hasValue = $true }
        }
        if ($hasValue) {
            $r | Add-Member -NotePropertyName '__Row' -NotePropertyValue $i -Force
            $out += $r
        }
    }
    return $out
}

function V($row, [string] $col) {
    $p = $row.PSObject.Properties[$col]
    if ($null -eq $p -or $null -eq $p.Value) { return $null }
    if ($p.Value -is [string] -and $p.Value.Trim() -eq '') { return $null }
    return $p.Value
}
function S($row, [string] $col) { $v = V $row $col; if ($null -eq $v) { $null } else { ([string]$v).Trim() } }
function Split-Multi([string] $s) { if (-not $s) { @() } else { @($s -split '[;,]' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } }
function ConvertTo-Bool($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [bool]) { return $v }
    switch -Regex (([string]$v).Trim()) { '^(yes|y|true|1)$' { return $true } '^(no|n|false|0)$' { return $false } }
    throw "Invalid Yes/No value '$v'"
}

$Data = [ordered]@{}
foreach ($n in 'Units', 'Vendors', 'Technology', 'Applications', 'Licenses', 'AppTechMap', 'LicenseFinancials') {
    $Data[$n] = @(Read-Sheet $n)
    Write-Host ("{0,-18} {1,4} rows" -f $n, $Data[$n].Count)
}

# ----------------------------------------------------------------------------------------------
# Validation
# ----------------------------------------------------------------------------------------------
Write-Host "`nValidating ..." -ForegroundColor Cyan
$emailRx = '^[^@\s]+@[^@\s]+\.[^@\s]+$'
$allEmails = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

function Test-Required($sheet, $row, [string[]] $cols) {
    foreach ($c in $cols) { if ($null -eq (V $row $c)) { Add-Err $sheet $row.__Row "$c is required" } }
}
function Test-Choice($sheet, $row, [string] $col, [string] $set) {
    $v = S $row $col
    if ($v -and ($Choice[$set] -notcontains $v)) { Add-Err $sheet $row.__Row "$col '$v' is not one of: $($Choice[$set] -join ', ')" }
}
function Test-Email($sheet, $row, [string] $col) {
    $v = S $row $col
    if ($v) {
        if ($v -notmatch $emailRx) { Add-Err $sheet $row.__Row "$col '$v' is not an email address" }
        else { [void]$allEmails.Add($v) }
    }
}
function Test-Date($sheet, $row, [string] $col) {
    try { [void](ConvertTo-RegistryDate (V $row $col)) } catch { Add-Err $sheet $row.__Row "$col : $($_.Exception.Message)" }
}
function Test-Number($sheet, $row, [string] $col) {
    $v = V $row $col
    if ($null -ne $v) { $d = 0.0; if (-not [double]::TryParse([string]$v, [ref]$d) -or $d -lt 0) { Add-Err $sheet $row.__Row "$col '$v' must be a number >= 0" } }
}
function Test-Bool($sheet, $row, [string] $col) {
    try { [void](ConvertTo-Bool (V $row $col)) } catch { Add-Err $sheet $row.__Row "$col : $($_.Exception.Message)" }
}
function Test-Ids($sheet, $rows, [string] $col, [string] $prefix) {
    $seen = @{}
    foreach ($r in $rows) {
        $id = S $r $col
        if (-not $id) { continue }
        if ($id -notmatch "^$prefix-\d{3,}$") { Add-Err $sheet $r.__Row "$col '$id' must look like $prefix-001" }
        if ($seen.ContainsKey($id)) { Add-Err $sheet $r.__Row "$col '$id' duplicates row $($seen[$id])" } else { $seen[$id] = $r.__Row }
    }
}
function Get-Set($rows, [string] $col) {
    $h = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $rows) { $v = S $r $col; if ($v) { [void]$h.Add($v) } }
    return , $h
}

# Units / Vendors
foreach ($r in $Data.Units)   { Test-Required 'Units' $r @('UnitName'); Test-Email 'Units' $r 'UnitHeadEmail' }
foreach ($r in $Data.Vendors) { Test-Required 'Vendors' $r @('VendorName') }
$unitNames   = Get-Set $Data.Units 'UnitName'
$vendorNames = Get-Set $Data.Vendors 'VendorName'

# Technology
Test-Ids 'Technology' $Data.Technology 'TechID' 'TEC'
foreach ($r in $Data.Technology) {
    Test-Required 'Technology' $r @('ProductName', 'Vendor', 'TechType', 'TechOwnerEmail')
    Test-Choice 'Technology' $r 'TechType' 'TechType'
    Test-Choice 'Technology' $r 'Standard' 'Standard'
    Test-Email 'Technology' $r 'TechOwnerEmail'
    Test-Date 'Technology' $r 'EndOfSupportDate'
    $v = S $r 'Vendor'; if ($v -and -not $vendorNames.Contains($v)) { Add-Warn "Vendor '$v' (Technology row $($r.__Row)) is not on the Vendors sheet; it will be created." }
}
$techIds = Get-Set $Data.Technology 'TechID'

# Applications
Test-Ids 'Applications' $Data.Applications 'AppID' 'APP'
foreach ($r in $Data.Applications) {
    Test-Required 'Applications' $r @('ApplicationName', 'Description', 'BusinessOwnerEmail', 'TechnicalOwnerEmail', 'SupportGroup',
        'OwningUnit', 'Criticality', 'Lifecycle', 'HostingModel', 'DataClassification', 'InternetFacing', 'LastReviewDate')
    foreach ($c in 'Criticality', 'Lifecycle', 'HostingModel', 'DRAvailable') { Test-Choice 'Applications' $r $c $c }
    Test-Email 'Applications' $r 'BusinessOwnerEmail'; Test-Email 'Applications' $r 'TechnicalOwnerEmail'
    foreach ($c in 'GoLiveDate', 'RetirementDate', 'LastReviewDate') { Test-Date 'Applications' $r $c }
    Test-Number 'Applications' $r 'RTO'; Test-Number 'Applications' $r 'RPO'
    Test-Bool 'Applications' $r 'InternetFacing'
    $u = S $r 'OwningUnit'; if ($u -and -not $unitNames.Contains($u)) { Add-Warn "Unit '$u' (Applications row $($r.__Row)) is not on the Units sheet; it will be created without a Unit Head." }
    $crit = S $r 'Criticality'
    if ($crit -in 'Critical', 'High' -and ($null -eq (V $r 'RTO') -or $null -eq (V $r 'RPO'))) { Add-Warn "Applications row $($r.__Row): $crit app without RTO/RPO (lowers completeness)." }
}
$appIds = Get-Set $Data.Applications 'AppID'

# Licenses
Test-Ids 'Licenses' $Data.Licenses 'LicenseID' 'LIC'
foreach ($r in $Data.Licenses) {
    Test-Required 'Licenses' $r @('Title', 'ItemType', 'Vendor', 'StartDate', 'ExpiryDate', 'NoticePeriodDays', 'AutoRenew',
        'LicenseOwnerEmail', 'RenewalOwnerEmail', 'RenewalStatus')
    foreach ($c in 'ItemType', 'LicenseModel', 'RenewalStatus') { Test-Choice 'Licenses' $r $c $c }
    foreach ($c in 'StartDate', 'ExpiryDate') { Test-Date 'Licenses' $r $c }
    Test-Number 'Licenses' $r 'NoticePeriodDays'; Test-Number 'Licenses' $r 'Quantity'
    Test-Bool 'Licenses' $r 'AutoRenew'
    Test-Email 'Licenses' $r 'LicenseOwnerEmail'; Test-Email 'Licenses' $r 'RenewalOwnerEmail'
    $t = S $r 'TechID'; $type = S $r 'ItemType'
    if ($t -and -not $techIds.Contains($t)) { Add-Err 'Licenses' $r.__Row "TechID '$t' is not on the Technology sheet" }
    if (-not $t -and $type -notin 'Domain', 'Cloud Commitment') { Add-Warn "Licenses row $($r.__Row): no TechID (required except Domain / Cloud Commitment; lowers completeness)." }
    foreach ($a in (Split-Multi (S $r 'RelatedAppIDs'))) { if (-not $appIds.Contains($a)) { Add-Err 'Licenses' $r.__Row "RelatedAppIDs '$a' is not on the Applications sheet" } }
    $v = S $r 'Vendor'; if ($v -and -not $vendorNames.Contains($v)) { Add-Warn "Vendor '$v' (Licenses row $($r.__Row)) is not on the Vendors sheet; it will be created." }
}
$licIds = Get-Set $Data.Licenses 'LicenseID'

# Map
$pairs = @{}
foreach ($r in $Data.AppTechMap) {
    Test-Required 'AppTechMap' $r @('AppID', 'TechID')
    $a = S $r 'AppID'; $t = S $r 'TechID'
    if ($a -and -not $appIds.Contains($a)) { Add-Err 'AppTechMap' $r.__Row "AppID '$a' is not on the Applications sheet (map rows need explicit IDs)" }
    if ($t -and -not $techIds.Contains($t)) { Add-Err 'AppTechMap' $r.__Row "TechID '$t' is not on the Technology sheet" }
    foreach ($e in (Split-Multi (S $r 'Environment'))) { if ($Choice.Environment -notcontains $e) { Add-Err 'AppTechMap' $r.__Row "Environment '$e' is not one of: $($Choice.Environment -join ', ')" } }
    $k = "$a-$t"; if ($pairs.ContainsKey($k)) { Add-Err 'AppTechMap' $r.__Row "Duplicate pair $k (row $($pairs[$k]))" } else { $pairs[$k] = $r.__Row }
}

# Financials
foreach ($r in $Data.LicenseFinancials) {
    Test-Required 'LicenseFinancials' $r @('LicenseID')
    $l = S $r 'LicenseID'; if ($l -and -not $licIds.Contains($l)) { Add-Err 'LicenseFinancials' $r.__Row "LicenseID '$l' is not on the Licenses sheet" }
    Test-Number 'LicenseFinancials' $r 'AnnualCostTHB'
}

foreach ($w in $script:Warnings) { Write-Warning $w }
if ($script:Errors.Count -gt 0) {
    Write-Host "`n$($script:Errors.Count) error(s):" -ForegroundColor Red
    $script:Errors | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    throw 'Validation failed. Fix the data and run again.'
}
Write-Host "Validation passed ($($allEmails.Count) distinct owner emails)." -ForegroundColor Green
if ($ValidateOnly) { return }
if (-not $SiteUrl -or -not $ClientId) { throw 'SiteUrl and ClientId are required to import.' }

# ----------------------------------------------------------------------------------------------
# Completeness (same rules as flow F4, implementation/03-flows/F4-Record-Maintenance.md)
# ----------------------------------------------------------------------------------------------
# Integer rounding identical to F4: (n*100 + floor(d/2)) div d
function Get-Pct([bool[]] $checks) {
    $n = @($checks | Where-Object { $_ }).Count; $d = $checks.Count
    [int][Math]::Floor((100 * $n + [Math]::Floor($d / 2)) / $d)
}
function Has($v) { $null -ne $v -and -not ($v -is [string] -and $v -eq '') }

function Get-AppCompleteness([hashtable] $v) {
    $crit = $v.Criticality -in 'Critical', 'High'
    Get-Pct @(
        (Has $v.AppID), (Has $v.Title), (Has $v.Description), (Has $v.BusinessOwner), (Has $v.TechnicalOwner),
        (Has $v.SupportGroup), (Has $v.OwningUnit), (Has $v.Criticality), (Has $v.Lifecycle), (Has $v.HostingModel),
        (Has $v.DataClassification), (Has $v.LastReviewDate),
        ((-not $crit) -or (Has $v.RTO)), ((-not $crit) -or (Has $v.RPO)),
        (($v.Lifecycle -ne 'Retiring') -or (Has $v.RetirementDate))
    )
}
function Get-TechCompleteness([hashtable] $v) {
    Get-Pct @((Has $v.TechID), (Has $v.Title), (Has $v.Vendor), (Has $v.TechType), (Has $v.TechOwner))
}
function Get-LicCompleteness([hashtable] $v) {
    $needsTech = $v.ItemType -notin 'Domain', 'Cloud Commitment'
    Get-Pct @(
        (Has $v.LicenseID), (Has $v.Title), (Has $v.ItemType), ((-not $needsTech) -or (Has $v.Technology)), (Has $v.Vendor),
        (Has $v.StartDate), (Has $v.ExpiryDate), (Has $v.NoticePeriodDays), (Has $v.LicenseOwner), (Has $v.RenewalOwner),
        (Has $v.RenewalStatus)
    )
}

# ----------------------------------------------------------------------------------------------
# Connect and resolve users
# ----------------------------------------------------------------------------------------------
Connect-PnPOnline -Url $SiteUrl -Interactive -ClientId $ClientId
$webRel = (Get-PnPWeb -Includes ServerRelativeUrl).ServerRelativeUrl.TrimEnd('/')
function L([string] $url) { Get-PnPList -Identity "$webRel/$url" }
$Lists = @{
    Units = L 'Lists/RefUnits'; Vendors = L 'Lists/RefVendors'; Technology = L 'Lists/Technology'
    Applications = L 'Lists/Applications'; Licenses = L 'Lists/Licenses'; Map = L 'Lists/AppTechMap'; Config = L 'Lists/Config'
}
$finList = try { L 'Lists/LicenseFinancials' } catch { $null }

Write-Host "`nResolving $($allEmails.Count) users ..." -ForegroundColor Cyan
$badUsers = @()
foreach ($e in $allEmails) {
    try { [void](New-PnPUser -LoginName $e) } catch { $badUsers += $e }
}
if ($badUsers.Count) { throw "These emails do not resolve to users: $($badUsers -join ', ')" }

# ----------------------------------------------------------------------------------------------
# Import helpers
# ----------------------------------------------------------------------------------------------
function Get-Index($list, [string] $keyField) {
    $h = @{}
    foreach ($it in (Get-PnPListItem -List $list -PageSize 2000 -Fields 'ID', $keyField)) {
        $k = [string]$it[$keyField]; if ($k) { $h[$k] = $it.Id }
    }
    return $h
}
function Get-NextNo($existingKeys, $dataKeys, [string] $prefix) {
    $max = 0
    foreach ($k in @($existingKeys) + @($dataKeys)) {
        if ($k -match "^$prefix-(\d+)$") { $n = [int]$Matches[1]; if ($n -gt $max) { $max = $n } }
    }
    return $max
}
function Add-Item($list, [hashtable] $values) {
    $clean = @{}
    foreach ($k in $values.Keys) { if (Has $values[$k]) { $clean[$k] = $values[$k] } }
    (Add-PnPListItem -List $list -Values $clean).Id
}
function Url([string] $u) { if ($u) { "$u, $u" } else { $null } }

$stats = [ordered]@{}

# Units
$unitIdx = Get-Index $Lists.Units 'Title'
$created = 0
foreach ($r in $Data.Units) {
    $n = S $r 'UnitName'; if ($unitIdx.ContainsKey($n)) { continue }
    $unitIdx[$n] = Add-Item $Lists.Units @{ Title = $n; UnitHead = (S $r 'UnitHeadEmail') }; $created++
}
foreach ($r in $Data.Applications) {
    $n = S $r 'OwningUnit'; if ($n -and -not $unitIdx.ContainsKey($n)) { $unitIdx[$n] = Add-Item $Lists.Units @{ Title = $n }; $created++ }
}
$stats.Units = $created

# Vendors
$vendorIdx = Get-Index $Lists.Vendors 'Title'
$created = 0
foreach ($r in $Data.Vendors) {
    $n = S $r 'VendorName'; if ($vendorIdx.ContainsKey($n)) { continue }
    $vendorIdx[$n] = Add-Item $Lists.Vendors @{ Title = $n; AccountManager = (S $r 'AccountManager'); SupportContact = (S $r 'SupportContact'); Remarks = (S $r 'Remarks') }
    $created++
}
foreach ($r in @($Data.Technology) + @($Data.Licenses)) {
    $n = S $r 'Vendor'; if ($n -and -not $vendorIdx.ContainsKey($n)) { $vendorIdx[$n] = Add-Item $Lists.Vendors @{ Title = $n }; $created++ }
}
$stats.Vendors = $created

# Technology
$techIdx = Get-Index $Lists.Technology 'TechID'
$nextTech = Get-NextNo $techIdx.Keys $techIds 'TEC'
$created = 0; $skipped = 0
foreach ($r in $Data.Technology) {
    $id = S $r 'TechID'
    if (-not $id) { $nextTech++; $id = 'TEC-{0:D3}' -f $nextTech; $r.TechID = $id; Write-Host "    assigned $id to $(S $r 'ProductName')" }
    if ($techIdx.ContainsKey($id)) { $skipped++; continue }
    $v = @{
        TechID = $id; Title = (S $r 'ProductName'); Vendor = $vendorIdx[(S $r 'Vendor')]; TechType = (S $r 'TechType')
        Version = (S $r 'Version'); EndOfSupportDate = (ConvertTo-RegistryDate (V $r 'EndOfSupportDate'))
        TechOwner = (S $r 'TechOwnerEmail'); Standard = (S $r 'Standard'); Remarks = (S $r 'Remarks')
    }
    $v.Completeness = Get-TechCompleteness $v
    $techIdx[$id] = Add-Item $Lists.Technology $v; $created++
}
$stats.Technology = "$created created, $skipped skipped (exist)"

# Applications
$appIdx = Get-Index $Lists.Applications 'AppID'
$nextApp = Get-NextNo $appIdx.Keys $appIds 'APP'
$created = 0; $skipped = 0
foreach ($r in $Data.Applications) {
    $id = S $r 'AppID'
    if (-not $id) { $nextApp++; $id = 'APP-{0:D3}' -f $nextApp; $r.AppID = $id; Write-Host "    assigned $id to $(S $r 'ApplicationName')" }
    if ($appIdx.ContainsKey($id)) { $skipped++; continue }
    $last = ConvertTo-RegistryDate (V $r 'LastReviewDate')
    $v = @{
        AppID = $id; Title = (S $r 'ApplicationName'); Description = (S $r 'Description')
        BusinessOwner = (S $r 'BusinessOwnerEmail'); TechnicalOwner = (S $r 'TechnicalOwnerEmail')
        SupportGroup = (S $r 'SupportGroup'); OwningUnit = $unitIdx[(S $r 'OwningUnit')]
        Criticality = (S $r 'Criticality'); CriticalityConfirmed = $false; Lifecycle = (S $r 'Lifecycle')
        HostingModel = (S $r 'HostingModel'); CloudAccountRef = (S $r 'CloudAccountRef')
        DataClassification = (S $r 'DataClassification'); InternetFacing = (ConvertTo-Bool (V $r 'InternetFacing'))
        RTO = (V $r 'RTO'); RPO = (V $r 'RPO'); DRAvailable = (S $r 'DRAvailable')
        ConsumingEntities = ((Split-Multi (S $r 'ConsumingEntities')) -join ',')
        RepoURL = (Url (S $r 'RepoURL')); DocURL = (Url (S $r 'DocURL'))
        GoLiveDate = (ConvertTo-RegistryDate (V $r 'GoLiveDate')); RetirementDate = (ConvertTo-RegistryDate (V $r 'RetirementDate'))
        LastReviewDate = $last; NextReviewDate = $(if ($last) { $last.AddDays(365) } else { $null })
        Remarks = (S $r 'Remarks')
    }
    $v.Completeness = Get-AppCompleteness $v
    $appIdx[$id] = Add-Item $Lists.Applications $v; $created++
}
$stats.Applications = "$created created, $skipped skipped (exist)"

# Licenses
$licIdx = Get-Index $Lists.Licenses 'LicenseID'
$nextLic = Get-NextNo $licIdx.Keys $licIds 'LIC'
$created = 0; $skipped = 0
foreach ($r in $Data.Licenses) {
    $id = S $r 'LicenseID'
    if (-not $id) { $nextLic++; $id = 'LIC-{0:D3}' -f $nextLic; $r.LicenseID = $id; Write-Host "    assigned $id to $(S $r 'Title')" }
    if ($licIdx.ContainsKey($id)) { $skipped++; continue }
    $techRef = S $r 'TechID'
    $related = @(Split-Multi (S $r 'RelatedAppIDs') | ForEach-Object { $appIdx[$_] }) -join ','
    $v = @{
        LicenseID = $id; Title = (S $r 'Title'); ItemType = (S $r 'ItemType')
        Technology = $(if ($techRef) { $techIdx[$techRef] } else { $null }); RelatedApplication = $related
        Vendor = $vendorIdx[(S $r 'Vendor')]; LicenseModel = (S $r 'LicenseModel'); Quantity = (V $r 'Quantity')
        StartDate = (ConvertTo-RegistryDate (V $r 'StartDate')); ExpiryDate = (ConvertTo-RegistryDate (V $r 'ExpiryDate'))
        NoticePeriodDays = (V $r 'NoticePeriodDays'); AutoRenew = (ConvertTo-Bool (V $r 'AutoRenew'))
        ContractRef = (S $r 'ContractRef'); LicenseOwner = (S $r 'LicenseOwnerEmail'); RenewalOwner = (S $r 'RenewalOwnerEmail')
        RenewalStatus = (S $r 'RenewalStatus'); Remarks = (S $r 'Remarks')
    }
    $v.Completeness = Get-LicCompleteness $v
    $licIdx[$id] = Add-Item $Lists.Licenses $v; $created++
}
$stats.Licenses = "$created created, $skipped skipped (exist)"

# Map
$mapIdx = Get-Index $Lists.Map 'Title'
$created = 0; $skipped = 0
foreach ($r in $Data.AppTechMap) {
    $a = S $r 'AppID'; $t = S $r 'TechID'; $key = "$a-$t"
    if ($mapIdx.ContainsKey($key)) { $skipped++; continue }
    $mapIdx[$key] = Add-Item $Lists.Map @{
        Title = $key; Application = $appIdx[$a]; Technology = $techIdx[$t]
        Environment = ((Split-Multi (S $r 'Environment')) -join ','); UsageNote = (S $r 'UsageNote')
    }
    $created++
}
$stats.Map = "$created created, $skipped skipped (exist)"

# Financials
if ($Data.LicenseFinancials.Count) {
    if (-not $finList) { Write-Warning 'License_Financials list not found (CostOption B?). Financial rows skipped.' }
    else {
        $finIdx = Get-Index $finList 'Title'
        $created = 0
        foreach ($r in $Data.LicenseFinancials) {
            $l = S $r 'LicenseID'; if ($finIdx.ContainsKey($l)) { continue }
            $finIdx[$l] = Add-Item $finList @{ Title = $l; AnnualCost = (V $r 'AnnualCostTHB'); ContractDoc = (Url (S $r 'ContractDocLink')); Remarks = (S $r 'Remarks') }
            $created++
        }
        $stats.Financials = $created
    }
}

# Config counters
$cfg = Get-PnPListItem -List $Lists.Config -PageSize 500
foreach ($pair in @(@('LastAppNo', $nextApp), @('LastTechNo', $nextTech), @('LastLicenseNo', $nextLic))) {
    $item = $cfg | Where-Object { $_['Title'] -eq $pair[0] } | Select-Object -First 1
    if (-not $item) { Write-Warning "Config key $($pair[0]) missing"; continue }
    $current = [int]("0" + [string]$item['ConfigValue'])
    if ($pair[1] -gt $current) { Set-PnPListItem -List $Lists.Config -Identity $item.Id -Values @{ ConfigValue = [string]$pair[1] } | Out-Null }
}

Write-Host "`nImport complete:" -ForegroundColor Green
$stats.GetEnumerator() | ForEach-Object { Write-Host ("  {0,-13} {1}" -f $_.Key, $_.Value) }
Write-Host "  Counters     LastAppNo=$nextApp LastTechNo=$nextTech LastLicenseNo=$nextLic"
