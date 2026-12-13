# F21: Encrypted Trash and controlled deletion

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Protects against accidental deletion while still allowing permanent removal.

## Behaviour and workflow

- Delete moves to Trash (still encrypted, included in backups).
- Restore from Trash any time within 30 days; list shows days remaining.
- Permanent delete and Empty Trash require Touch ID.
- Items older than 30 days are purged after unlock.

## Platforms

macOS.

## Data and validation

—

## Interfaces and trust boundary

`VaultEngine.moveToTrash/restoreFromTrash/purge/emptyTrash/purgeExpiredTrash`.

## Security: threats and controls

T14; residual risks 8, 10, 11. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testTrashLifecycleAndExpiry`

## Accessibility and performance

—

## Known limitations

Expiry uses the Mac clock.

## Code

`VaultEngine.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
