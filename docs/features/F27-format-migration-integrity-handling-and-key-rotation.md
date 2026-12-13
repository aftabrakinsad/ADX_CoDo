# F27: Format migration, integrity handling and key rotation

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Keeps formats safe to evolve and keys replaceable.

## Behaviour and workflow

- Readers reject newer versions without modifying anything; fixtures for every released format are kept in the repo.
- Key rotation re-encrypts everything under a new VRK and Keychain generation; crash-safe ordering.
- Integrity failures stop at a recovery screen.

## Platforms

macOS.

## Data and validation

—

## Interfaces and trust boundary

`LocalHeader.parse`, `BackupFormat.preflight`, `VaultEngine.rotateKey`.

## Security: threats and controls

T3, T13; ADR-016. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testNewerFormatRejectedWithoutModification`
- `testKeyRotation`
- `testKeyRotationReencryptsEverything`
- fixtures

## Accessibility and performance

—

## Known limitations

No migrations exist yet (v1 is the first format).

## Code

`LocalVault.swift`, `VaultEngine.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
