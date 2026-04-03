#Requires -Version 5.1
# ================================================================
# Corporate Connection Purge Tool v1.0
# ================================================================
# Scans a personal PC for residual corporate account connections
# (credentials, tokens, OneDrive sync, Office cache, browser data)
# and removes them after user confirmation.
#
# Designed for employees who have removed a work account from their
# personal PC but find residual connections persisting.
#
# Usage: Right-click > Run with PowerShell
#    OR: powershell -ExecutionPolicy Bypass -File "CorporatePurge.ps1"
#
# Safe by design:
#   - Scans first, shows everything it found
#   - Asks for explicit confirmation before any deletion
#   - Produces a full before/after report on your Desktop
#   - Never touches anything outside the matched search terms
#   - Flags items requiring manual action separately
#
# Author: Rob Clark | Loungebeast Tools
# ================================================================

param(
    [string[]]$SearchTerms,
    [string]$CompanyName
)

# ── SETUP ───────────────────────────────────────────────────────
$ErrorActionPreference = "SilentlyContinue"
$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$reportPath = "$env:USERPROFILE\Desktop\CorporatePurge_Report_$timestamp.txt"

# ── BRANDING ────────────────────────────────────────────────────
function Write-Banner {
    Write-Host ""
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host "  CORPORATE CONNECTION PURGE TOOL v1.0" -ForegroundColor Cyan
    Write-Host "  Loungebeast Tools" -ForegroundColor DarkGray
    Write-Host "  ============================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Write-Section {
    param([string]$Text)
    Write-Host ""
    Write-Host "  --- $Text ---" -ForegroundColor Yellow
    Write-Host ""
}

# ── INPUT COLLECTION ────────────────────────────────────────────
Write-Banner

if (-not $CompanyName) {
    Write-Host "  This tool removes residual corporate account connections" -ForegroundColor White
    Write-Host "  from your personal PC after you have removed the work" -ForegroundColor White
    Write-Host "  account from Windows Settings." -ForegroundColor White
    Write-Host ""
    $CompanyName = Read-Host "  Enter your company name (e.g. Contoso, Acme Corp)"
    if ([string]::IsNullOrWhiteSpace($CompanyName)) {
        Write-Host "  No company name entered. Exiting." -ForegroundColor Red
        Read-Host "  Press Enter to exit"
        exit
    }
}

if (-not $SearchTerms -or $SearchTerms.Count -eq 0) {
    Write-Host ""
    Write-Host "  Default search will look for: '$CompanyName'" -ForegroundColor Gray
    Write-Host "  You can add extra terms (email domains, SharePoint URLs, etc.)" -ForegroundColor Gray
    Write-Host ""
    $extraInput = Read-Host "  Extra search terms (comma-separated, or press Enter to skip)"

    $SearchTerms = @($CompanyName.ToLower())
    if (-not [string]::IsNullOrWhiteSpace($extraInput)) {
        $extras = $extraInput -split "," | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ -ne "" }
        $SearchTerms += $extras
    }
}

$SearchTerms = $SearchTerms | Select-Object -Unique

Write-Host ""
Write-Host "  Company:      $CompanyName" -ForegroundColor White
Write-Host "  Search terms: $($SearchTerms -join ', ')" -ForegroundColor White
Write-Host ""

# ── CORE ENGINE ─────────────────────────────────────────────────
$findings = [System.Collections.ArrayList]::new()

# PurgeType: RegKey, RegValue, File, Folder, Credential, Manual
function Add-Finding {
    param(
        [string]$Category,
        [string]$Location,
        [string]$Detail,
        [string]$MatchedTerm,
        [string]$PurgeType,
        [string]$PurgeTarget,
        [string]$PurgeExtra
    )
    $null = $findings.Add([PSCustomObject]@{
        Category    = $Category
        Location    = $Location
        Detail      = $Detail
        MatchedTerm = $MatchedTerm
        PurgeType   = $PurgeType
        PurgeTarget = $PurgeTarget
        PurgeExtra  = $PurgeExtra
    })
}

function Test-Match {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $lower = $Text.ToLower()
    foreach ($term in $SearchTerms) {
        if ($lower.Contains($term.ToLower())) { return $term }
    }
    return $null
}

# ── PHASE 1: SCAN ──────────────────────────────────────────────
Write-Section "PHASE 1: SCANNING"

# 1. Credential Manager
Write-Host "  [1/9] Credential Manager..." -ForegroundColor Gray
try {
    $cmdkeyOutput = cmdkey /list 2>&1 | Out-String
    $credBlocks = $cmdkeyOutput -split "(?=\s*Target:)" | Where-Object { $_.Trim() -ne "" }
    foreach ($block in $credBlocks) {
        $match = Test-Match $block
        if ($match) {
            $targetLine = ($block -split "`n" | Where-Object { $_ -match "Target:\s*(.+)" } | Select-Object -First 1)
            $target = if ($targetLine -match "Target:\s*(.+)") { $Matches[1].Trim() } else { "Unknown" }
            Add-Finding "Credential Manager" $target "Stored credential" $match "Credential" $target ""
        }
    }
}
catch { }

# 2. OneDrive Registry
Write-Host "  [2/9] OneDrive configuration..." -ForegroundColor Gray
$odRegPaths = @(
    "HKCU:\Software\Microsoft\OneDrive\Accounts\Business1",
    "HKCU:\Software\Microsoft\OneDrive\Accounts\Business2",
    "HKCU:\Software\Microsoft\OneDrive\Tenants"
)
foreach ($regPath in $odRegPaths) {
    if (Test-Path $regPath) {
        $subKeys = Get-ChildItem -Path $regPath -Recurse -ErrorAction SilentlyContinue
        foreach ($sub in $subKeys) {
            $match = Test-Match $sub.Name
            if ($match) {
                Add-Finding "OneDrive Registry" $sub.PSPath "OneDrive account config" $match "RegKey" $sub.PSPath ""
            }
        }
        $props = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
        if ($props) {
            foreach ($prop in $props.PSObject.Properties) {
                $match = Test-Match "$($prop.Name) $($prop.Value)"
                if ($match -and $prop.Name -notmatch "^PS") {
                    Add-Finding "OneDrive Registry" $regPath "$($prop.Name)" $match "RegValue" $regPath $prop.Name
                }
            }
        }
    }
}

# 3. OneDrive Sync Folder
Write-Host "  [3/9] OneDrive sync folders..." -ForegroundColor Gray
$odBusinessDirs = Get-ChildItem -Path $env:USERPROFILE -Directory -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -like "*OneDrive*" -or $_.Name -like "*SharePoint*" }
foreach ($dir in $odBusinessDirs) {
    $match = Test-Match $dir.Name
    if ($match) {
        $size = (Get-ChildItem -Path $dir.FullName -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        $sizeMB = [math]::Round($size / 1MB, 1)
        Add-Finding "OneDrive Sync Folder" $dir.FullName "Sync folder ($sizeMB MB)" $match "Manual" $dir.FullName "Contains synced files - review before deleting"
    }
}

# 4. Office Identity and Auth Cache (the big one)
Write-Host "  [4/9] Office identity and auth cache..." -ForegroundColor Gray

# Find the corporate ADAL identity GUID
$identitiesPath = "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\Identities"
$corpIdentityGuids = @()
if (Test-Path $identitiesPath) {
    $idKeys = Get-ChildItem -Path $identitiesPath -ErrorAction SilentlyContinue
    foreach ($idKey in $idKeys) {
        $props = Get-ItemProperty -Path $idKey.PSPath -ErrorAction SilentlyContinue
        $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Value)" }) -join " "
        $match = Test-Match $allText
        if ($match) {
            $guidName = $idKey.PSChildName
            $corpIdentityGuids += $guidName
            Add-Finding "Office Identity" $idKey.PSPath "Corporate identity profile" $match "RegKey" $idKey.PSPath ""
        }
    }
}

# Also check Profiles path for ADAL identities
$profilesPath = "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\Profiles"
if (Test-Path $profilesPath) {
    $profKeys = Get-ChildItem -Path $profilesPath -ErrorAction SilentlyContinue
    foreach ($profKey in $profKeys) {
        $props = Get-ItemProperty -Path $profKey.PSPath -ErrorAction SilentlyContinue
        $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Value)" }) -join " "
        $match = Test-Match $allText
        if ($match) {
            $guidName = $profKey.PSChildName
            if ($guidName -notin $corpIdentityGuids) { $corpIdentityGuids += $guidName }
            Add-Finding "Office Identity" $profKey.PSPath "Corporate identity profile" $match "RegKey" $profKey.PSPath ""
        }
    }
}

# Clean TrustedSiteUrlForUserAgentVersionInfo (multi-line value - needs editing not deletion)
$identityRoot = "HKCU:\Software\Microsoft\Office\16.0\Common\Identity"
if (Test-Path $identityRoot) {
    $idProps = Get-ItemProperty -Path $identityRoot -ErrorAction SilentlyContinue
    if ($idProps.TrustedSiteUrlForUserAgentVersionInfo) {
        $match = Test-Match $idProps.TrustedSiteUrlForUserAgentVersionInfo
        if ($match) {
            Add-Finding "Office Identity" $identityRoot "TrustedSiteUrlForUserAgentVersionInfo" $match "RegValueEdit" $identityRoot "TrustedSiteUrlForUserAgentVersionInfo"
        }
    }
}

# DocToIdMapping - delete corporate identity subkeys
$docMapPath = "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\DocToIdMapping"
if (Test-Path $docMapPath) {
    $docMapKeys = Get-ChildItem -Path $docMapPath -ErrorAction SilentlyContinue
    foreach ($dmKey in $docMapKeys) {
        $props = Get-ItemProperty -Path $dmKey.PSPath -ErrorAction SilentlyContinue
        $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" }) -join " "
        $match = Test-Match $allText
        if ($match) {
            Add-Finding "Office Auth Cache" $dmKey.PSPath "Document-to-identity mapping" $match "RegKey" $dmKey.PSPath ""
        }
    }
}

# SPOCookieCache
$spoPath = "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\SPOCookieCache"
if (Test-Path $spoPath) {
    $spoKeys = Get-ChildItem -Path $spoPath -ErrorAction SilentlyContinue
    foreach ($spoKey in $spoKeys) {
        $props = Get-ItemProperty -Path $spoKey.PSPath -ErrorAction SilentlyContinue
        $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" }) -join " "
        $match = Test-Match $allText
        if ($match) {
            Add-Finding "Office Auth Cache" $spoKey.PSPath "SharePoint cookie cache" $match "RegKey" $spoKey.PSPath ""
        }
    }
}

# ServiceAuthInfoCache - remove individual corporate values
$authCachePaths = @(
    "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\ServiceAuthInfoCache\ADALServerToServiceParams",
    "HKCU:\Software\Microsoft\Office\16.0\Common\Identity\ServiceAuthInfoCache\CredStoreKeyToAuthScheme"
)
foreach ($acp in $authCachePaths) {
    if (Test-Path $acp) {
        $props = Get-ItemProperty -Path $acp -ErrorAction SilentlyContinue
        foreach ($prop in $props.PSObject.Properties) {
            if ($prop.Name -match "^PS") { continue }
            $match = Test-Match "$($prop.Name) $($prop.Value)"
            if ($match) {
                Add-Finding "Office Auth Cache" $acp "Auth token: $($prop.Name)" $match "RegValue" $acp $prop.Name
            }
        }
    }
}

# Server Cache - delete entire subtrees with corporate URLs
$serverCachePath = "HKCU:\Software\Microsoft\Office\16.0\Common\Internet\Server Cache"
if (Test-Path $serverCachePath) {
    $scKeys = Get-ChildItem -Path $serverCachePath -ErrorAction SilentlyContinue
    foreach ($scKey in $scKeys) {
        $match = Test-Match $scKey.PSChildName
        if ($match) {
            Add-Finding "Office Server Cache" $scKey.PSPath "Cached server path" $match "RegKey" $scKey.PSPath ""
        }
    }
}

# WebServiceCache
$wscBasePath = "HKCU:\Software\Microsoft\Office\16.0\Common\Internet\WebServiceCache\AllUsers"
if (Test-Path $wscBasePath) {
    $wscKeys = Get-ChildItem -Path $wscBasePath -ErrorAction SilentlyContinue
    foreach ($wscKey in $wscKeys) {
        $match = Test-Match $wscKey.PSChildName
        if ($match) {
            Add-Finding "Office Web Cache" $wscKey.PSPath "Web service cache" $match "RegKey" $wscKey.PSPath ""
        }
    }
}

# ServicesManagerCache - corporate identity connections
$smcPath = "HKCU:\Software\Microsoft\Office\16.0\Common\ServicesManagerCache\Identities"
if (Test-Path $smcPath) {
    $smcKeys = Get-ChildItem -Path $smcPath -ErrorAction SilentlyContinue
    foreach ($smcKey in $smcKeys) {
        $smcSubs = Get-ChildItem -Path $smcKey.PSPath -ErrorAction SilentlyContinue
        foreach ($sub in $smcSubs) {
            $props = Get-ItemProperty -Path $sub.PSPath -ErrorAction SilentlyContinue
            $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" }) -join " "
            $match = Test-Match $allText
            if ($match) {
                Add-Finding "Office Services Cache" $sub.PSPath "Service connection" $match "RegKey" $sub.PSPath ""
            }
        }
    }
}

# 5. Office AppData files
Write-Host "  [5/9] Office AppData cache files..." -ForegroundColor Gray
$officeDataPath = "$env:LOCALAPPDATA\Microsoft\Office\16.0"
if (Test-Path $officeDataPath) {
    # MRU folders for corporate identity
    foreach ($guid in $corpIdentityGuids) {
        $mruFolder = Join-Path "$officeDataPath\aggmru" $guid
        if (Test-Path $mruFolder) {
            Add-Finding "Office MRU Files" $mruFolder "Recent file list for corporate identity" $CompanyName "Folder" $mruFolder ""
        }
    }
    # Wef/webview2 folders for corporate identity
    foreach ($guid in $corpIdentityGuids) {
        $wefFolder = Join-Path "$officeDataPath\Wef\webview2" $guid
        if (Test-Path $wefFolder) {
            Add-Finding "Office WebView Cache" $wefFolder "WebView cache for corporate identity" $CompanyName "Folder" $wefFolder ""
        }
    }
    # Individual files with corporate references
    $cacheFiles = @(
        "$officeDataPath\DisplayForm\UrlFriendlyPathMapping3.json",
        "$officeDataPath\ResourceInfoCache\data.json"
    )
    foreach ($cf in $cacheFiles) {
        if (Test-Path $cf) {
            $content = Get-Content -Path $cf -Raw -ErrorAction SilentlyContinue
            $match = Test-Match $content
            if ($match) {
                Add-Finding "Office Cache File" $cf "Contains corporate references" $match "File" $cf ""
            }
        }
    }
    # Also check personal MRU for cross-contamination
    $personalMru = Get-ChildItem -Path "$officeDataPath\aggmru" -Directory -ErrorAction SilentlyContinue |
                   Where-Object { $_.Name -notin $corpIdentityGuids }
    foreach ($pmru in $personalMru) {
        $mruFiles = Get-ChildItem -Path $pmru.FullName -File -Filter "*.json" -ErrorAction SilentlyContinue
        foreach ($mf in $mruFiles) {
            $content = Get-Content -Path $mf.FullName -Raw -ErrorAction SilentlyContinue
            $match = Test-Match $content
            if ($match) {
                Add-Finding "Office MRU Cross-ref" $mf.FullName "Personal MRU references corporate content" $match "Manual" $mf.FullName "Review - may contain personal file history mixed with corporate"
            }
        }
    }
}

# 6. Azure AD / WAM / TokenBroker
Write-Host "  [6/9] Azure AD tokens and broker cache..." -ForegroundColor Gray
$tbPath = "$env:LOCALAPPDATA\Microsoft\TokenBroker\Cache"
if (Test-Path $tbPath) {
    $tbFiles = Get-ChildItem -Path $tbPath -File -ErrorAction SilentlyContinue
    foreach ($file in $tbFiles) {
        $content = Get-Content -Path $file.FullName -Raw -ErrorAction SilentlyContinue
        $match = Test-Match $content
        if ($match) {
            Add-Finding "Token Broker" $file.FullName "Cached authentication token" $match "File" $file.FullName ""
        }
    }
}

# WorkplaceJoin
$wpjPaths = @(
    "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo"
)
foreach ($wpj in $wpjPaths) {
    if (Test-Path $wpj) {
        $wpjKeys = Get-ChildItem -Path $wpj -ErrorAction SilentlyContinue
        foreach ($key in $wpjKeys) {
            $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
            $allText = ($props.PSObject.Properties | ForEach-Object { "$($_.Value)" }) -join " "
            $match = Test-Match $allText
            if ($match) {
                Add-Finding "Workplace Join" $key.PSPath "Device registration" $match "RegKey" $key.PSPath ""
            }
        }
    }
}

# 7. Browser profiles
Write-Host "  [7/9] Browser profiles..." -ForegroundColor Gray
$browserPaths = @(
    @{ Name = "Microsoft Edge"; Path = "$env:LOCALAPPDATA\Microsoft\Edge\User Data" },
    @{ Name = "Google Chrome";  Path = "$env:LOCALAPPDATA\Google\Chrome\User Data" }
)
foreach ($browser in $browserPaths) {
    if (Test-Path $browser.Path) {
        $profiles = Get-ChildItem -Path $browser.Path -Directory -ErrorAction SilentlyContinue |
                   Where-Object { $_.Name -match "^(Default|Profile)" }
        foreach ($profile in $profiles) {
            $prefsFile = Join-Path $profile.FullName "Preferences"
            if (Test-Path $prefsFile) {
                $content = Get-Content -Path $prefsFile -Raw -ErrorAction SilentlyContinue
                $match = Test-Match $content
                if ($match) {
                    Add-Finding "Browser Profile" $prefsFile "$($browser.Name) - $($profile.Name)" $match "Manual" $prefsFile "Open $($browser.Name) > Settings > Passwords and clear corporate entries"
                }
            }
            foreach ($dbName in @("Web Data", "Login Data")) {
                $dbFile = Join-Path $profile.FullName $dbName
                if (Test-Path $dbFile) {
                    try {
                        $bytes = [System.IO.File]::ReadAllBytes($dbFile)
                        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
                        $match = Test-Match $text
                        if ($match) {
                            Add-Finding "Browser Saved Data" $dbFile "$($browser.Name) - $dbName" $match "Manual" $dbFile "Open $($browser.Name) > Settings > Passwords/Autofill and clear corporate entries"
                        }
                    }
                    catch { }
                }
            }
        }
    }
}

# 8. Teams cache
Write-Host "  [8/9] Teams cache..." -ForegroundColor Gray
$teamsPaths = @(
    "$env:LOCALAPPDATA\Packages\MSTeams_8wekyb3d8bbwe",
    "$env:LOCALAPPDATA\Packages\MicrosoftTeams_8wekyb3d8bbwe",
    "$env:APPDATA\Microsoft\Teams"
)
foreach ($tp in $teamsPaths) {
    if (Test-Path $tp) {
        $tFiles = Get-ChildItem -Path $tp -Recurse -File -ErrorAction SilentlyContinue |
                  Where-Object { $_.Length -lt 5MB -and $_.Extension -match '\.(json|txt|log|xml)$' }
        foreach ($tf in $tFiles) {
            $content = Get-Content -Path $tf.FullName -Raw -ErrorAction SilentlyContinue
            $match = Test-Match $content
            if ($match) {
                Add-Finding "Teams Cache" $tf.FullName "Cached Teams data" $match "File" $tf.FullName ""
            }
        }
    }
}

# 9. SyncEngines, mapped drives, env vars, scheduled tasks
Write-Host "  [9/9] Sync engines, drives, environment, tasks..." -ForegroundColor Gray

$syncPath = "HKCU:\Software\SyncEngines\Providers\OneDrive"
if (Test-Path $syncPath) {
    $syncKeys = Get-ChildItem -Path $syncPath -ErrorAction SilentlyContinue
    foreach ($key in $syncKeys) {
        $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
        $allVals = ($props.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join " "
        $match = Test-Match $allVals
        if ($match) {
            Add-Finding "OneDrive SyncEngine" $key.PSPath "Sync provider registration" $match "RegKey" $key.PSPath ""
        }
    }
}

# Mapped drives
try {
    $drives = Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.DisplayRoot }
    foreach ($drive in $drives) {
        $match = Test-Match "$($drive.DisplayRoot)"
        if ($match) {
            Add-Finding "Mapped Drive" "$($drive.Name):" $drive.DisplayRoot $match "Manual" "$($drive.Name):" "Disconnect via File Explorer"
        }
    }
}
catch { }

# Scheduled tasks
try {
    $tasks = Get-ScheduledTask -ErrorAction SilentlyContinue
    foreach ($task in $tasks) {
        $match = Test-Match "$($task.TaskName) $($task.TaskPath) $($task.Description)"
        if ($match) {
            Add-Finding "Scheduled Task" $task.TaskPath $task.TaskName $match "Manual" $task.TaskPath "Unregister via Task Scheduler"
        }
    }
}
catch { }

# ── PHASE 1 RESULTS ────────────────────────────────────────────
Write-Section "SCAN RESULTS"

if ($findings.Count -eq 0) {
    Write-Host "  No $CompanyName references found. Your PC appears clean." -ForegroundColor Green
    Write-Host ""
    "No $CompanyName references found. PC is clean. Scanned $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Out-File -FilePath $reportPath -Encoding UTF8
    Write-Host "  Report saved to: $reportPath" -ForegroundColor Gray
    Read-Host "  Press Enter to exit"
    exit
}

# Deduplicate by PurgeTarget
$deduped = $findings | Sort-Object PurgeTarget -Unique

# Split into auto-purgeable and manual
$autoPurge = $deduped | Where-Object { $_.PurgeType -in @("RegKey", "RegValue", "RegValueEdit", "File", "Folder", "Credential") }
$manualItems = $deduped | Where-Object { $_.PurgeType -eq "Manual" }

# Summary by category
$grouped = $deduped | Group-Object -Property Category | Sort-Object Name

Write-Host "  Found $($deduped.Count) unique items referencing '$CompanyName':" -ForegroundColor Red
Write-Host ""

foreach ($group in $grouped) {
    $autoCount = ($group.Group | Where-Object { $_.PurgeType -ne "Manual" }).Count
    $manualCount = ($group.Group | Where-Object { $_.PurgeType -eq "Manual" }).Count
    $label = "  $($group.Name)"
    $counts = ""
    if ($autoCount -gt 0) { $counts += "$autoCount removable" }
    if ($manualCount -gt 0) {
        if ($counts -ne "") { $counts += ", " }
        $counts += "$manualCount manual"
    }
    Write-Host ("  {0,-35} {1}" -f $group.Name, "($counts)") -ForegroundColor White
}

Write-Host ""
Write-Host "  Auto-removable items:  $($autoPurge.Count)" -ForegroundColor White
Write-Host "  Manual review items:   $($manualItems.Count)" -ForegroundColor DarkYellow
Write-Host ""

if ($manualItems.Count -gt 0) {
    Write-Host "  MANUAL ACTION REQUIRED (cannot be auto-removed):" -ForegroundColor DarkYellow
    foreach ($mi in $manualItems) {
        Write-Host "    > $($mi.Category): $($mi.Location)" -ForegroundColor DarkYellow
        Write-Host "      Action: $($mi.PurgeExtra)" -ForegroundColor Gray
    }
    Write-Host ""
}

if ($autoPurge.Count -eq 0) {
    Write-Host "  Nothing to auto-remove. Only manual items found." -ForegroundColor Yellow
    Write-Host "  Follow the manual actions listed above." -ForegroundColor Yellow
    Read-Host "  Press Enter to exit"
    exit
}

# ── PHASE 2: CONFIRMATION ──────────────────────────────────────
Write-Section "PHASE 2: CONFIRMATION"

Write-Host "  Ready to remove $($autoPurge.Count) items." -ForegroundColor White
Write-Host "  This will delete registry keys, cached files, and credentials." -ForegroundColor White
Write-Host "  Your personal accounts and PC functionality will NOT be affected." -ForegroundColor Green
Write-Host ""
$confirm = Read-Host "  Type YES to proceed, or anything else to abort"

if ($confirm -ne "YES") {
    Write-Host ""
    Write-Host "  Aborted. Nothing was changed." -ForegroundColor Yellow

    # Still save the scan report
    $scanReport = [System.Text.StringBuilder]::new()
    $null = $scanReport.AppendLine("CORPORATE CONNECTION SCAN REPORT (NO ACTION TAKEN)")
    $null = $scanReport.AppendLine("Company: $CompanyName")
    $null = $scanReport.AppendLine("Scanned: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    $null = $scanReport.AppendLine("User aborted before purge.")
    $null = $scanReport.AppendLine("Total findings: $($deduped.Count)")
    $null = $scanReport.AppendLine("================================================================")
    foreach ($item in $deduped) {
        $null = $scanReport.AppendLine("  [$($item.PurgeType)] $($item.Category) | $($item.Location)")
    }
    $scanReport.ToString() | Out-File -FilePath $reportPath -Encoding UTF8

    Write-Host "  Scan-only report saved to: $reportPath" -ForegroundColor Gray
    Read-Host "  Press Enter to exit"
    exit
}

# ── PHASE 3: PURGE ─────────────────────────────────────────────
Write-Section "PHASE 3: PURGING"

$successCount = 0
$failCount = 0
$purgeLog = [System.Collections.ArrayList]::new()

foreach ($item in $autoPurge) {
    $status = "UNKNOWN"
    $detail = ""

    switch ($item.PurgeType) {
        "Credential" {
            try {
                $target = $item.PurgeTarget
                $output = cmdkey /delete:"$target" 2>&1 | Out-String
                if ($output -match "successfully deleted" -or $LASTEXITCODE -eq 0) {
                    $status = "REMOVED"
                } else {
                    $status = "FAILED"
                    $detail = $output.Trim()
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
        "RegKey" {
            try {
                if (Test-Path $item.PurgeTarget) {
                    Remove-Item -Path $item.PurgeTarget -Recurse -Force -ErrorAction Stop
                    $status = "REMOVED"
                } else {
                    $status = "ALREADY GONE"
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
        "RegValue" {
            try {
                if (Test-Path $item.PurgeTarget) {
                    Remove-ItemProperty -Path $item.PurgeTarget -Name $item.PurgeExtra -Force -ErrorAction Stop
                    $status = "REMOVED"
                } else {
                    $status = "ALREADY GONE"
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
        "RegValueEdit" {
            try {
                $currentVal = (Get-ItemProperty -Path $item.PurgeTarget -Name $item.PurgeExtra -ErrorAction Stop).$($item.PurgeExtra)
                $lines = $currentVal -split "`r?`n" | Where-Object {
                    $m = Test-Match $_
                    $m -eq $null
                }
                $newVal = ($lines | Where-Object { $_.Trim() -ne "" }) -join "`r`n"
                if ($newVal -ne $currentVal) {
                    Set-ItemProperty -Path $item.PurgeTarget -Name $item.PurgeExtra -Value $newVal -ErrorAction Stop
                    $status = "EDITED"
                    $detail = "Removed corporate URLs, kept personal entries"
                } else {
                    $status = "NO CHANGE"
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
        "File" {
            try {
                if (Test-Path $item.PurgeTarget) {
                    Remove-Item -Path $item.PurgeTarget -Force -ErrorAction Stop
                    $status = "REMOVED"
                } else {
                    $status = "ALREADY GONE"
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
        "Folder" {
            try {
                if (Test-Path $item.PurgeTarget) {
                    Remove-Item -Path $item.PurgeTarget -Recurse -Force -ErrorAction Stop
                    $status = "REMOVED"
                } else {
                    $status = "ALREADY GONE"
                }
            }
            catch {
                $status = "FAILED"
                $detail = $_.Exception.Message
            }
        }
    }

    if ($status -in @("REMOVED", "EDITED", "ALREADY GONE")) {
        $successCount++
        Write-Host "  [OK] $($item.Category) - $($item.PurgeTarget)" -ForegroundColor Green
    } else {
        $failCount++
        Write-Host "  [!!] $($item.Category) - $($item.PurgeTarget) ($detail)" -ForegroundColor Red
    }

    $null = $purgeLog.Add([PSCustomObject]@{
        Status   = $status
        Category = $item.Category
        Target   = $item.PurgeTarget
        Detail   = $detail
    })
}

# ── PHASE 4: FINAL REPORT ──────────────────────────────────────
Write-Section "PHASE 4: REPORT"

$report = [System.Text.StringBuilder]::new()
$null = $report.AppendLine("================================================================")
$null = $report.AppendLine("CORPORATE CONNECTION PURGE REPORT")
$null = $report.AppendLine("================================================================")
$null = $report.AppendLine("Tool:        Corporate Connection Purge Tool v1.0")
$null = $report.AppendLine("Company:     $CompanyName")
$null = $report.AppendLine("Search:      $($SearchTerms -join ', ')")
$null = $report.AppendLine("Computer:    $env:COMPUTERNAME")
$null = $report.AppendLine("User:        $env:USERNAME")
$null = $report.AppendLine("Date:        $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$null = $report.AppendLine("================================================================")
$null = $report.AppendLine("")
$null = $report.AppendLine("SUMMARY")
$null = $report.AppendLine("  Total items found:     $($deduped.Count)")
$null = $report.AppendLine("  Auto-removed:          $successCount")
$null = $report.AppendLine("  Failed:                $failCount")
$null = $report.AppendLine("  Manual action needed:  $($manualItems.Count)")
$null = $report.AppendLine("")

if ($manualItems.Count -gt 0) {
    $null = $report.AppendLine("MANUAL ACTIONS REQUIRED")
    $null = $report.AppendLine("----------------------------------------------------------------")
    foreach ($mi in $manualItems) {
        $null = $report.AppendLine("  Category:  $($mi.Category)")
        $null = $report.AppendLine("  Location:  $($mi.Location)")
        $null = $report.AppendLine("  Action:    $($mi.PurgeExtra)")
        $null = $report.AppendLine("")
    }
}

$null = $report.AppendLine("PURGE LOG")
$null = $report.AppendLine("----------------------------------------------------------------")
foreach ($entry in $purgeLog) {
    $null = $report.AppendLine("  [$($entry.Status)] $($entry.Category)")
    $null = $report.AppendLine("    Target: $($entry.Target)")
    if ($entry.Detail) {
        $null = $report.AppendLine("    Detail: $($entry.Detail)")
    }
    $null = $report.AppendLine("")
}

$null = $report.AppendLine("================================================================")
$null = $report.AppendLine("END OF REPORT")
$null = $report.AppendLine("")
$null = $report.AppendLine("RECOMMENDED NEXT STEPS:")
$null = $report.AppendLine("  1. Restart your PC")
$null = $report.AppendLine("  2. Open OneDrive and confirm only your personal account is listed")
$null = $report.AppendLine("  3. Open Office apps and check File > Account for stale connections")
$null = $report.AppendLine("  4. Complete any manual actions listed above")
$null = $report.AppendLine("  5. Run this tool again to verify clean state")

$report.ToString() | Out-File -FilePath $reportPath -Encoding UTF8

Write-Host ""
Write-Host "  ============================================================" -ForegroundColor Cyan
Write-Host "  PURGE COMPLETE" -ForegroundColor Cyan
Write-Host "  ============================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Removed:  $successCount items" -ForegroundColor Green
Write-Host "  Failed:   $failCount items" -ForegroundColor $(if ($failCount -gt 0) { "Red" } else { "Green" })
Write-Host "  Manual:   $($manualItems.Count) items (see report)" -ForegroundColor DarkYellow
Write-Host ""
Write-Host "  Report:   $reportPath" -ForegroundColor White
Write-Host ""
Write-Host "  NEXT: Restart your PC, then run this tool again to verify." -ForegroundColor Yellow
Write-Host ""
Read-Host "  Press Enter to exit"
