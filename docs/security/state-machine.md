# Authentication state machine

Implementation: `Sources/SecretVaultCore/Session/AuthStateMachine.swift`; driven by `VaultEngine`.

```
                 vaultCreated / restoreCompleted
   ┌─────────┐ ─────────────────────────────────► ┌────────┐
   │ noVault │                                    │ locked │◄──────────────┐
   └─────────┘ ◄──── vaultDestroyed (any) ─────── └───┬────┘               │
                                                      │ unlockRequested     │ authCancelled / authFailed /
                                                      ▼                     │ backgrounded / systemLocked
                                              ┌────────────────┐            │
                                              │ authenticating │────────────┘
                                              └───────┬────────┘
                                                      │ authSucceeded  (only after the Keychain released the VRK
                                                      ▼                 and the vault opened and verified)
                                               ┌──────────┐  backgrounded / systemLocked / idleTimeout / userLocked
                                               │ unlocked │ ─────────────────────────────────────────► locked
                                               └──────────┘
   locked/authenticating ── bindingInvalidated ──► recoveryRequired ── restoreCompleted ──► locked
   locked/authenticating/unlocked ── integrityFailure ──► integrityError ── restoreCompleted ──► locked
```

Rules

* `.unlocked` is reachable **only** from `.authenticating` via `.authSucceeded` (exhaustively tested
  in `testOnlyOneRouteToUnlocked`). Events invalid for the current state are ignored.
* Cancellation and failure never lead to a weaker path; there is no password or PIN fallback.
* `bindingInvalidated` is raised when the Keychain reports the item missing (errSecItemNotFound),
  which is what happens after a Touch ID enrollment change.
* Recovery never bypasses biometrics: restore creates a new vault whose new key is again
  biometry-bound, and the vault must then be unlocked normally.

Lock triggers (macOS)

| Trigger | Source |
|---|---|
| App deactivated, hidden or window minimised | `NSApplication.didResignActive`, `didHide`, `NSWindow.didMiniaturize` |
| Screen locked, display sleep, system sleep, fast user switch | `com.apple.screenIsLocked`, `NSWorkspace` notifications |
| Idle timeout (default 60 s, 15–900) | key/mouse activity monitor, 5-second check |
| Manual | Vault ▸ Lock Now (⌃⌘L), toolbar |

Deactivation caused by the Touch ID dialog or an Open/Save panel is ignored while that interaction
is in progress (`AppModel.isInteractingWithSystemUI`); otherwise unlocking would immediately re-lock.

Re-authentication (`SensitiveOperation`)

| Operation | Fresh Touch ID |
|---|---|
| Reveal a concealed value, show a TOTP code, copy | if the last Touch ID was more than *reveal grace* seconds ago (default 30, 0–300); always if the clock went backwards |
| Export, permanent delete, empty Trash, delete vault, rotate key, change settings | always |

Fresh authorisation re-reads the VRK from the Keychain (new prompt; reuse duration 0) and compares it
in constant time with the key the vault is open with.
