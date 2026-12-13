# F10: Secure notes

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Encrypted free text.

## Behaviour and workflow

- Multi-line note, concealed until revealed.

## Platforms

macOS.

## Data and validation

Required, ≤ 900 KiB.

## Interfaces and trust boundary

`SecretPayload.secureNote`.

## Security: threats and controls

T8, T10. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testEveryKindRoundTrips`
- fixture NFD title note

## Accessibility and performance

—

## Known limitations

Plain text only (no rich text).

## Code

`Model/Records.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
