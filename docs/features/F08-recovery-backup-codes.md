# F08: Recovery / backup codes

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Keeps 2FA recovery codes and tracks which have been used.

## Behaviour and workflow

- Paste a whole list (one code per line) with a live count.
- Each code has a 'used' checkbox; used codes are struck through; list shows 'N of M unused'.
- Codes are concealed until revealed; individual codes can be copied.
- Ticking a code as used or unused is an edit: it asks for Touch ID / Face ID every time (ADR-020).

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

1–500 codes; each ≤ 1 KiB, single line. Order and exact text (including spaces) preserved.

## Interfaces and trust boundary

`SecretPayload.recoveryCodes` with per-code IDs.

## Security: threats and controls

T8, T9. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testValidationRejectsInvalidRecords` (empty list, multi-line code)
- fixture `Discord codes` incl. ' spaced code '

## Accessibility and performance

Checkboxes keyboard-toggleable.

## Known limitations

—

## Code

`MainViews.swift` (`RecoveryCodesView`), `RecordEditor.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-14 — ticking a code requires a fresh biometric check.
