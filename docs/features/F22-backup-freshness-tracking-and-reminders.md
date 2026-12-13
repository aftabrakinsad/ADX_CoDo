# F22: Backup freshness tracking and reminders

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Makes it obvious when a lost Mac would mean lost changes.

## Behaviour and workflow

- Manifest tracks content revision and the revision of the last *verified* export.
- Persistent banner and sidebar status while they differ.
- Settings changes don't count as content.

## Platforms

macOS.

## Data and validation

—

## Interfaces and trust boundary

`Manifest.hasUnbackedChanges`, `BackupBanner`.

## Security: threats and controls

T14. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testBackupFreshness`
- `testSettingsChangeDoesNotBumpContentRevision`

## Accessibility and performance

—

## Known limitations

Can't know whether the exported file still exists where it was saved.

## Code

`Local/Manifest.swift`, `MainViews.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
