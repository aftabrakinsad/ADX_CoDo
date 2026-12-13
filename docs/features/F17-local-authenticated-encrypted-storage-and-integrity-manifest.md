# F17: Local authenticated encrypted storage and integrity manifest

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Stores the vault so that any tampering or corruption is detected.

## Behaviour and workflow

- Single file in SV-LOCAL-1 format; per-record keys; authenticated manifest with record digests.
- Atomic replace on every save; only changed records re-encrypted.
- Integrity failure → dedicated screen; nothing auto-repaired.

## Platforms

macOS.

## Data and validation

Strict parsing and limits (SV-LOCAL-1 §2, §5).

## Interfaces and trust boundary

`LocalVault`, `Manifest`, `AtomicFile`.

## Security: threats and controls

T3, T13, T15; ADR-010, ADR-019. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Integrity error explains restore.

## Acceptance tests

- `LocalVaultTests` (tamper every byte, substitution, rollback-of-record, newer format, crash at every write step, permissions, no plaintext)
- `FixtureInteropTests.testOpensReferenceLocalVault`

## Accessibility and performance

Saves rewrite the file; fine for ≤ 20 000 items.

## Known limitations

Whole-file rollback (residual risk 3).

## Code

`Local/LocalVault.swift`, `Local/Manifest.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
