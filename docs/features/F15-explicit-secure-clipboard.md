# F15: Explicit secure clipboard

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Copies a secret only when the user deliberately allows it.

## Behaviour and workflow

- Off by default on macOS; Settings explains Universal Clipboard before enabling.
- Copy re-authorises (grace window), marks the item Concealed/Transient, clears after 10–120 s only if the clipboard still holds it.
- Cleared on lock and on quit (if still ours).

## Platforms

macOS (iOS path: localOnly + expiration, unbuilt).

## Data and validation

—

## Interfaces and trust boundary

`SecureClipboard`.

## Security: threats and controls

T9; ADR-012. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Copy while disabled → explanation.

## Acceptance tests

- `testClipboardClearsOnlyOwnContent`
- `testClipboardAutoClear`

## Accessibility and performance

Toast confirms the copy and the clear time.

## Known limitations

Residual risk 4.

## Code

`Sources/SecretVaultApple/PlatformSecurity.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
