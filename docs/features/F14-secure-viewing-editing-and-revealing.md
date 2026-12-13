# F14: Secure viewing, editing and revealing

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Shows secrets only on purpose and edits them safely.

## Behaviour and workflow

- Concealed values shown as dots; Reveal requires Touch ID (unless within the reveal grace window) and auto-hides after 30 s.
- Secret text isn't selectable; copying goes through F15.
- Editor sheet enables macOS Secure Event Input; single-line secrets use SecureField.
- Values saved exactly as entered.

## Platforms

macOS.

## Data and validation

Per-type validation (F06–F12).

## Interfaces and trust boundary

`VaultEngine.authorize(.reveal)` re-fetches the VRK.

## Security: threats and controls

T8, T10, AUTH-05. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Cancelled Touch ID leaves value hidden.

## Acceptance tests

- `testReauthorizationUsesKeyStore`
- `testReauthPolicy`

## Accessibility and performance

Reveal/Hide are buttons with text labels.

## Known limitations

TextEditor isn't a secure field (residual risk 6).

## Code

`MainViews.swift` (`SecretRow`), `RecordEditor.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
