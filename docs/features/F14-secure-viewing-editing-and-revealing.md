# F14: Secure viewing, editing and revealing

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Shows secrets only on purpose and edits them safely.

## Behaviour and workflow

- Concealed values shown as dots; Reveal requires Touch ID / Face ID (unless within the reveal grace window) and auto-hides after 30 s.
- Long values (emails, URLs, keys) stay on one line and scroll sideways: never hyphenated or cut.
- Secret text isn't selectable; copying goes through F15.
- **Edit** asks for Touch ID / Face ID every time, before the editor opens (ADR-020). That one check covers saving the item and the editor's show-value buttons. If the editor stays open longer than 15 minutes, Save asks again rather than losing the changes.
- The editor enables macOS Secure Event Input; single-line secrets use SecureField.
- Values saved exactly as entered.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Per-type validation (F06–F12).

## Interfaces and trust boundary

`VaultEngine.authorize(.reveal)` re-fetches the VRK. `VaultEngine.authorizeEdit(id:reason:)` grants one save of one item; `save` of an existing item without that grant throws `authorizationRequired`, so the rule holds in the engine, not just the UI.

## Security: threats and controls

T8, T10, T19; AUTH-05; ADR-020. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Cancelled Touch ID leaves value hidden.

## Acceptance tests

- `testReauthorizationUsesKeyStore`
- `testReauthPolicy`
- `testEveryEditNeedsAFreshBiometricCheck`

## Accessibility and performance

Reveal/Hide are buttons with text labels.

## Known limitations

TextEditor isn't a secure field (residual risk 6).

## Code

`MainViews.swift` (`SecretRow`), `RecordEditor.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-13 — values scroll instead of wrapping or hyphenating.
- 2026-12-14 — every edit needs a fresh biometric check (ADR-020).
