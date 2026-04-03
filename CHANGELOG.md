# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0] - 2026-04-03

### Added
- Initial release
- 9-area scan engine: Credential Manager, OneDrive registry, OneDrive sync folders, Office identity/auth cache, Office AppData, Azure AD/WAM/TokenBroker, browser profiles, Teams cache, sync engines/drives/tasks
- 4-phase interactive operation: Scan, Summary, Confirm, Purge
- 6 purge methods: RegKey, RegValue, RegValueEdit, File, Folder, Credential
- Manual action flagging for items requiring user intervention (browser passwords, sync folders)
- Company-agnostic parameterised input (works for any M365 tenant)
- Timestamped Desktop report generation (both scan-only and full purge modes)
- Deduplication of findings by purge target
- ASCII-safe output (no Unicode dependencies)
