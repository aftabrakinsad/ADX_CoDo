# F19: Fresh-device restoration

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Rebuilds the vault from a backup when the original Mac or key is gone.

## Behaviour and workflow

- Available from onboarding and from the Recovery/Integrity screens (not while a vault is usable).
- Creates a new vault ID, VRK and Keychain item; verifies the staged file; renames any old vault file aside; then requires Touch ID unlock.

## Platforms

macOS.

## Data and validation

Backup must pass preflight and authentication.

## Interfaces and trust boundary

`VaultEngine.restoreFromBackup`.

## Security: threats and controls

T14; SEC-05. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Wrong phrase/modified file → no change.

## Acceptance tests

- `testBindingInvalidationLeadsToRecovery`
- `testRestoreRefusedWhileVaultUsable`
- Second-Mac drill (manual)

## Accessibility and performance

—

## Known limitations

Restoring an old backup reverts to that point.

## Code

`VaultEngine.swift`, `OnboardingViews.swift` (`RestoreSheet`)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
