# F10: Secure notes

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Encrypted free text.

## Behaviour and workflow

- Multi-line note, concealed until revealed.

## Platforms

macOS 14+, iOS/iPadOS 17+.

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
