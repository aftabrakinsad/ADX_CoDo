# F19: Fresh-device restoration

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Rebuilds the vault from a backup when the original Mac or key is gone.

## Behaviour and workflow

- Available from onboarding and from the Recovery/Integrity screens (not while a vault is usable).
- Creates a new vault ID, VRK and Keychain item; verifies the staged file; renames any old vault file aside; then requires Touch ID unlock.
- The restored vault gets a fresh re-link section for its phrase, so a later fingerprint change can be confirmed with the phrase (F29).

## Platforms

macOS 14+, iOS/iPadOS 17+.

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
- 2026-12-15 — restored vaults include the re-link section.
