# F24: Security settings and local-only diagnostics

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Lets the user tune policy within safe bounds and see the security state without exposing secrets.

## Behaviour and workflow

- Idle timeout, reveal grace, clipboard opt-in and clear time; key rotation; delete vault (type DELETE).
- Saving settings requires Touch ID.
- Diagnostics: version, signing team, biometrics, vault path, permissions, backup exclusion, key presence, revision, recent audit events.
- Hosts the MAC-P01…P12 harness.

## Platforms

macOS.

## Data and validation

Ranges enforced in `VaultSettings.validate`.

## Interfaces and trust boundary

`SettingsSheet`, `DiagnosticsSheet`, `SecurityProofOfConcept`.

## Security: threats and controls

Diagnostics never show secret values or key bytes. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testBackupFreshness` (settings path)
- MAC-P01…P12

## Accessibility and performance

—

## Known limitations

Diagnostics are local only; nothing is sent anywhere.

## Code

`App/SecretVault/SettingsAndDiagnostics.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
