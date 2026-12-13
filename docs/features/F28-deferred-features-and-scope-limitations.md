# F28: Deferred features and scope limitations

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Records what v1 deliberately doesn't do.

## Behaviour and workflow

- Deferred: file attachments; iPhone/iPad apps; browser autofill; password generator; cloud sync or any network feature; Secure Enclave key wrapping; HOTP; rollback anchor; independent audit.
- Excluded: analytics, telemetry, accounts, backend.

## Platforms

—

## Data and validation

—

## Interfaces and trust boundary

—

## Security: threats and controls

Each deferral removes attack surface; see residual risks. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- —

## Accessibility and performance

—

## Known limitations

See [residual risks](../security/residual-risks.md).

## Code

—

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
