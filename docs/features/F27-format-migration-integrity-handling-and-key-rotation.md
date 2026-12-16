# F27: Format migration, integrity handling and key rotation

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Keeps formats safe to evolve and keys replaceable.

## Behaviour and workflow

- Readers reject newer versions without modifying anything; fixtures for every released format are kept in the repo.
- Key rotation re-encrypts everything under a new VRK and Keychain generation; crash-safe ordering.
- Integrity failures stop at a recovery screen.
- Key rotation keeps the re-link section working: its key wrap is re-sealed under the new key on every save, so the recovery phrase isn't needed to rotate.
- A re-link section that doesn't match the vault key, or one added or removed without re-encryption, is an integrity failure.

## Platforms

macOS 14+, iOS/iPadOS 17+.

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
- `testKeyRotationKeepsTheRelinkWorking`
- `testTamperedRelinkSectionIsAnIntegrityError`

## Accessibility and performance

—

## Known limitations

No migrations exist yet (v1 is the first format).

## Code

`LocalVault.swift`, `VaultEngine.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-15 — rotation and integrity checks cover the re-link section (ADR-021).
