# F21: Encrypted Trash and controlled deletion

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Protects against accidental deletion while still allowing permanent removal.

## Behaviour and workflow

- Move to Trash asks for Touch ID / Face ID every time (ADR-020); the item stays encrypted and is included in backups.
- Restore from Trash any time within 30 days (no prompt: restoring isn't a delete); the list shows days remaining.
- Permanent delete and Empty Trash require Touch ID / Face ID.
- Items older than 30 days are purged after unlock.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

—

## Interfaces and trust boundary

`VaultEngine.moveToTrash(_:reason:)` runs its own `.delete` check; `restoreFromTrash`, `purge`, `emptyTrash`, `purgeExpiredTrash`.

## Security: threats and controls

T14, T19; ADR-020; residual risks 8, 10, 11. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testTrashLifecycleAndExpiry`
- `testDeletingAlwaysNeedsAFreshBiometricCheck`

## Accessibility and performance

—

## Known limitations

Expiry uses the device clock.

## Code

`VaultEngine.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-14 — moving an item to the Trash needs a fresh biometric check (ADR-020).
