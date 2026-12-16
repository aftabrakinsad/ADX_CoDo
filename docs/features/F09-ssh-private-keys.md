# F09: SSH private keys

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Stores private keys as text without altering them.

## Behaviour and workflow

- Private key (concealed, monospaced, multi-line) and optional public key.
- Non-PEM text and BEGIN-without-END give warnings only.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Private key required, ≤ 256 KiB. Final newline preserved.

## Interfaces and trust boundary

`SecretPayload.sshPrivateKey`.

## Security: threats and controls

T10 (Secure Event Input while editing). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- fixture `Build server` byte check (`sshKeyUTF8Hex`)
- `testUnusualValuesProduceWarningsNotErrors`

## Accessibility and performance

—

## Known limitations

No ssh-agent integration; key validity isn't checked cryptographically.

## Code

`RecordValidator.warnings`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
