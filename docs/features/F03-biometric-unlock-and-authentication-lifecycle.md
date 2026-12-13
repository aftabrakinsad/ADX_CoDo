# F03: Biometric unlock and authentication lifecycle

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Opens the vault only after the Keychain releases the key through Touch ID; keeps the state machine honest.

## Behaviour and workflow

- Locked screen with 'Unlock with Touch ID' (no password field exists).
- Unlock reads the header, asks the Keychain for the matching key generation, verifies the entire file, then enters Unlocked.
- Cancel/failure → Locked; enrollment change → Recovery required; tampering → Integrity error.
- Expired Trash items are purged after unlock.

## Platforms

macOS.

## Data and validation

—

## Interfaces and trust boundary

`VaultEngine.unlock`, `AuthStateMachine`, `BiometricKeyStore.loadKey` (fresh LAContext, reuse 0, no fallback title).

## Security: threats and controls

T1, T2, T3. ADR-002, ADR-015. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Lockout → explains unlocking the Mac with its password re-enables Touch ID (that password still cannot open the vault).

## Acceptance tests

- `testCancelAndFailureFailClosed`
- `testBindingInvalidationLeadsToRecovery`
- `testIntegrityFailureState`
- `testOnlyOneRouteToUnlocked`
- MAC-P03…P06, P08, P09

## Accessibility and performance

Unlock of a 1 000-item vault decrypts in well under a second on M-series Macs (to be measured).

## Known limitations

Biometric sensor attacks out of scope.

## Code

`Session/VaultEngine.swift`, `Session/AuthStateMachine.swift`, `App/SecretVault/SecretVaultApp.swift` (`LockedView`)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
