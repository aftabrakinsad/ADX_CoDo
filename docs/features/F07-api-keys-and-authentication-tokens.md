# F07: API keys and authentication tokens

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Stores provider keys and tokens exactly as issued.

## Behaviour and workflow

- Fields: provider, key (concealed, monospaced), environment.
- No provider-specific format checks (keys aren't rejected for looking unusual).

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Key required, ≤ 64 KiB.

## Interfaces and trust boundary

`SecretPayload.apiKey`.

## Security: threats and controls

T8–T10. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testEveryKindRoundTrips`
- fixture `Old token` (trashed API key)

## Accessibility and performance

—

## Known limitations

—

## Code

`Model/Records.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
