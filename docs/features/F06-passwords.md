# F06: Passwords

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Stores login credentials.

## Behaviour and workflow

- Fields: username, password (concealed), website.
- Password entered in a SecureField with show/hide.
- Detail: reveal (Touch ID) and copy (if enabled).

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Password required, ≤ 64 KiB; username/website ≤ 2 KiB. No trimming; leading/trailing whitespace triggers a warning, not a change.

## Interfaces and trust boundary

`SecretPayload.password`.

## Security: threats and controls

T8–T10. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Validation errors shown inline in the editor.

## Acceptance tests

- `testByteExactRoundTrip`
- `testValidationRejectsInvalidRecords`
- `testUnusualValuesProduceWarningsNotErrors`

## Accessibility and performance

—

## Known limitations

No password generator or autofill in v1 (F28).

## Code

`Model/Records.swift`, `RecordEditor.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
