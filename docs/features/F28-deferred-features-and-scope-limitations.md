# F28: Deferred features and scope limitations

**Status:** Current scope (2026-12-15)

## Purpose

Records what v1 deliberately doesn't do.

## Behaviour and workflow

- Deferred: file attachments; browser autofill; password generator; automatic sync between devices (export and import a backup instead); cloud or any network feature; Secure Enclave key wrapping; HOTP; rollback anchor; independent security audit; App Store or TestFlight distribution (needs the paid Apple Developer Program).
- Built but not yet hardware-tested: the iPhone/iPad app (F26).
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
- 2026-12-15 — iPhone/iPad app moved out of the deferred list; sync and distribution listed.
