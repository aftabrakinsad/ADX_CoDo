# F22: Backup freshness tracking and reminders

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Makes it obvious when a lost Mac would mean lost changes.

## Behaviour and workflow

- Manifest tracks content revision and the revision of the last *verified* export.
- Persistent banner and sidebar status while they differ.
- Settings changes don't count as content.

## Platforms

macOS 14+, iOS/iPadOS 17+.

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
