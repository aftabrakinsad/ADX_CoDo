# F23: Backup verification and recovery drills

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Proves a backup actually opens with the phrase on paper.

## Behaviour and workflow

- Pick a backup, type the phrase from paper, see matching/different/only-here/only-in-backup counts.
- Nothing changes; the drill date is recorded and shown in Settings.
- Runbook covers a full restore on a second Mac.

## Platforms

macOS.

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
