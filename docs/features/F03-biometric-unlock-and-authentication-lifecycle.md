# F03: Biometric unlock and authentication lifecycle

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Opens the vault only after the Keychain releases the key through Touch ID; keeps the state machine honest.

## Behaviour and workflow

- Lock screen with "Unlock with Touch ID" / "Unlock with Face ID". There is no password field.
- The biometric request starts by itself when the lock screen appears and when the user comes back to the app. After a cancel or a failure it waits for the button, or for the next return to the app (ADR-023).
- On the Mac the Touch ID request is shown inside the window (`LAAuthenticationView`), with the reason and a Cancel button. A separate system dialog could open on another Space, for example when the app is full screen, and never be seen (ADR-023).
- Unlock reads the header, asks the Keychain for the matching key generation, verifies the entire file, then enters Unlocked.
- Cancel/failure → Locked. Enrollment change → Recovery required: the recovery phrase re-links the vault (F29), or a backup restores it. Tampering → Integrity error.
- Expired Trash items are purged after unlock.
- Reason strings shown in the prompt never contain item titles or field labels, because macOS writes them to its system log.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

—

## Interfaces and trust boundary

`VaultEngine.unlock`, `AuthStateMachine`, `BiometricKeyStore.loadKey` (fresh LAContext, reuse 0, no fallback title; on macOS the context is evaluated in-window via `BiometricKeyStore.presenter` before the Keychain read).

## Security: threats and controls

T1, T2, T18, T20, T21. ADR-002, ADR-015, ADR-021, ADR-023. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Lockout → explains unlocking the Mac with its password re-enables Touch ID (that password still cannot open the vault).

## Acceptance tests

- `testCancelAndFailureFailClosed`
- `testBindingInvalidationLeadsToRecovery`
- `testIntegrityFailureState`
- `testOnlyOneRouteToUnlocked`
- MAC-P03…P06, P08, P09
- `testNewVaultsCanBeRelinkedWithThePhraseAfterAFingerprintChange`
- Real enrollment change on hardware: [evidence](../testing/evidence/2026-12-15-fingerprint-change/README.md)

## Accessibility and performance

The in-window prompt has text labels and a Cancel button (Escape). Unlock of a 1 000-item vault decrypts in well under a second on M-series Macs (to be measured).

## Known limitations

Biometric sensor attacks out of scope.

## Code

`Session/VaultEngine.swift`, `Session/AuthStateMachine.swift`, `App/Shared/RootView.swift` (`LockedView`), `App/macOS/TouchIDPrompt.swift`, `App/Shared/AppModel.swift` (automatic prompt)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-13 — Touch ID shown inside the window; automatic prompt on the lock screen and on return (ADR-023).
- 2026-12-15 — enrollment change offers re-link with the recovery phrase (ADR-021); prompt reasons carry no vault content.
