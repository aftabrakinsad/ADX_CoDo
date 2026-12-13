# F02: Vault creation and key provisioning

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Creates the encrypted vault file and its Touch ID-bound key.

## Behaviour and workflow

- Generates a 16-byte vault ID and a 32-byte VRK from SecRandomCopyBytes.
- Stores the VRK as Keychain generation 1 (never overwrites an existing item).
- Writes an empty SV-LOCAL-1 file atomically with a phrase verifier in the manifest.
- If the file write fails, the new Keychain item is removed.

## Platforms

macOS (Keychain item is device-only).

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
