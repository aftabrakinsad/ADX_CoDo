# F02: Vault creation and key provisioning

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Creates the encrypted vault file and its Touch ID-bound key.

## Behaviour and workflow

- Generates a 16-byte vault ID and a 32-byte VRK from SecRandomCopyBytes.
- Stores the VRK as Keychain generation 1 (never overwrites an existing item).
- Writes an empty SV-LOCAL-1 file atomically with a phrase verifier in the manifest.
- If the file write fails, the new Keychain item is removed.
- Writes the fingerprint-change re-link section (SV-LOCAL-1 §8, ADR-021): a random re-link key wrapped by a key derived from the recovery phrase (Argon2id, 256 MiB), and the VRK wrapped by the re-link key.

## Platforms

macOS, iOS, iPadOS (the Keychain item is device-only).

## Data and validation

Phrase must be a valid 6-word phrase (F04).

## Interfaces and trust boundary

`VaultEngine.createVault` → `VaultKeyStore.storeNewKey` → `LocalVault.create`.

## Security: threats and controls

T1, T6. Device-only, non-sync item; random key independent of the user. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Existing vault → `vaultAlreadyExists`. Keychain errors mapped to readable messages.

## Acceptance tests

- `VaultEngineTests.testCreateUnlockLockRelock`
- `testCreateFailureRemovesKey` (fault injection)
- MAC-P02 (duplicate never overwrites)

## Accessibility and performance

Creation takes < 100 ms excluding the Touch ID unlock that follows.

## Known limitations

One vault per Mac user account.

## Code

`Sources/SecretVaultCore/Session/VaultEngine.swift`, `Local/LocalVault.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-15 — new vaults include the re-link section (ADR-021).
