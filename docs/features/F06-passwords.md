# F06: Passwords

**Status:** Implemented · tests written · build and hardware verification pending

## Purpose

Stores login credentials.

## Behaviour and workflow

- Fields: username, password (concealed), website.
- Password entered in a SecureField with show/hide.
- Detail: reveal (Touch ID) and copy (if enabled).

## Platforms

macOS.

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
