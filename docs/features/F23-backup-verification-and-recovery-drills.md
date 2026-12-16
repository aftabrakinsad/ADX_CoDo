# F23: Backup verification and recovery drills

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Proves a backup actually opens with the phrase on paper.

## Behaviour and workflow

- Pick a backup, type the phrase from paper, see matching/different/only-here/only-in-backup counts.
- Nothing changes; the drill date is recorded and shown in Settings.
- Runbook covers a full restore on a second Mac.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

—

## Interfaces and trust boundary

`VaultEngine.recoveryDrill`.

## Security: threats and controls

T14. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Wrong phrase → error.

## Acceptance tests

- `testRecoveryDrill`

## Accessibility and performance

—

## Known limitations

Doesn't test restore onto other hardware by itself.

## Code

`BackupSheets.swift` (`DrillSheet`), `docs/guides/recovery-runbook.md`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
