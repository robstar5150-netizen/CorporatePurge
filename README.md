# Corporate Connection Purge Tool

[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](https://docs.microsoft.com/en-us/powershell/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6.svg)](https://www.microsoft.com/windows)
[![No Admin Required](https://img.shields.io/badge/Admin-Not%20Required-brightgreen.svg)](#requirements)

**Find and remove the corporate account residue that Windows leaves behind.**

When you remove a work account from your personal PC via *Settings > Accounts > Access work or school*, Windows removes the account — but leaves behind cached authentication tokens, Office identity profiles, OneDrive registry entries, SharePoint URL caches, Teams data, and browser saved credentials.

This tool finds all of it, shows you exactly what it found, and removes it after your explicit confirmation.

---

## The Problem

A real-world scan on a personal PC after standard account removal found **184 residual corporate items** across:

| Category | Items Found |
|----------|-------------|
| Office Registry Cache | 158 |
| Office AppData Files | 14 |
| Azure AD / Identity Tokens | 10 |
| Browser Profile Data | 1 |
| OneDrive Sync Folder | 1 |

These items included live authentication tokens, cached SharePoint cookies, and tenant identity profiles — all persisting silently after the account was "removed."

## How It Works

```
Phase 1: SCAN      9 scan areas, company-agnostic search
Phase 2: SUMMARY   Categorised findings, auto vs manual split
Phase 3: CONFIRM   Explicit YES required — nothing happens without it
Phase 4: PURGE     Live OK/FAIL status, timestamped Desktop report
```

### What It Scans

1. **Credential Manager** — stored Windows and web credentials
2. **OneDrive Registry** — account config, sync provider registration
3. **OneDrive Sync Folders** — physical sync directories (flagged for manual review)
4. **Office Identity & Auth Cache** — ADAL profiles, SPO cookies, service auth tokens, doc-to-identity mappings, server cache, web service cache, services manager connections
5. **Office AppData** — MRU files, WebView cache, display form mappings, resource info cache
6. **Azure AD / WAM / TokenBroker** — cached authentication tokens, workplace join entries
7. **Browser Profiles** — Edge and Chrome preferences, saved passwords, autofill data (flagged for manual review)
8. **Teams Cache** — cached Teams data files
9. **Sync Engines, Drives, Environment, Tasks** — OneDrive sync registration, mapped drives, scheduled tasks

### Purge Methods

| Method | What It Does |
|--------|-------------|
| `RegKey` | Deletes entire registry key + subtree |
| `RegValue` | Deletes individual value from a shared key |
| `RegValueEdit` | Edits multi-value fields to remove corporate URLs while preserving personal entries |
| `File` | Deletes individual cache files |
| `Folder` | Deletes entire cache folders |
| `Credential` | Removes via `cmdkey /delete` |
| `Manual` | Flagged for user action (browser passwords, sync folders with user files) |

## Quick Start

### 1. Remove the corporate account first

Go to *Settings > Accounts > Access work or school* and remove the corporate account. This tool cleans up what that process misses.

### 2. Download and run

```powershell
# Option A: Right-click CorporatePurge.ps1 > Run with PowerShell

# Option B: From PowerShell
powershell -ExecutionPolicy Bypass -File "CorporatePurge.ps1"

# Option C: With parameters (skip prompts)
powershell -ExecutionPolicy Bypass -File "CorporatePurge.ps1" -CompanyName "Contoso" -SearchTerms "contoso","contoso.com","contoso.sharepoint.com"
```

### 3. Follow the prompts

- Enter your company name
- Optionally add extra search terms (email domains, SharePoint URLs)
- Review the scan results
- Type `YES` to confirm purge, or anything else to abort (scan report still saved)

### 4. After purge

1. Restart your PC
2. Open OneDrive — confirm only your personal account is listed
3. Open any Office app > *File > Account* — check for stale connections
4. Complete any manual actions listed in the report
5. Run the tool again to verify clean state

## Requirements

- Windows 10 or 11
- PowerShell 5.1 (included with Windows)
- **No admin rights required** for standard use
- No internet connection required
- No dependencies — single self-contained script

## Safety

- **Scan-first architecture** — always shows findings before any action
- **Explicit confirmation** — requires you to type `YES` to proceed
- **Full audit trail** — timestamped report saved to your Desktop
- **Targeted removal** — only touches items matching your search terms
- **Personal data preserved** — never modifies personal account entries
- **Abort-safe** — cancelling still saves the scan report for review

## Use Cases

- **BYOD offboarding** — employees cleaning corporate residue from personal devices
- **IT security audit** — verifying complete disconnection after account removal
- **MSP client transitions** — cleaning up after M365 tenant migrations
- **Personal hygiene** — anyone who had a work account on their personal PC

## Output

Every run produces a timestamped report on your Desktop:

```
CorporatePurge_Report_20260403_123456.txt
```

The report includes: scan parameters, summary counts, manual action items, full purge log with per-item status, and recommended next steps.

## Contributing

Issues and pull requests welcome. If you find a new cache location that the tool misses, please open an issue with the registry path or file location.

## License

[MIT](LICENSE) — use it, fork it, ship it.

---

Built by [Loungebeast](https://github.com/loungebeast)
