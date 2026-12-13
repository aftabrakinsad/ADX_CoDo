# F18: Manual encrypted backup export

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Produces a portable backup the user can store elsewhere.

## Behaviour and workflow

- Re-enter phrase → checked against the verifier → choose location → Touch ID → encrypt (Argon2id 64 MiB) → write → read back → decrypt → compare → mark exported.
- Includes Trash.
- Warns that cloud folders mean a copy leaves your devices.

## Platforms

macOS (sandbox: user-selected file only).

## Data and validation

—

## Interfaces and trust boundary

`AppModel.exportBackup`, `VaultEngine.makeBackup/confirmBackupWritten`, `BackupFormat.seal`.

## Security: threats and controls

T7, T14. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Write failure → message, export not marked.

## Acceptance tests

- `testBackupFreshness`
- `BackupFormatTests.testRoundTrip`
- `testExportRequiresThisVaultsPhrase`

## Accessibility and performance

Progress indicator during key derivation.

## Known limitations

—

## Code

`App/SecretVault/BackupSheets.swift`, `Backup/BackupFormat.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
