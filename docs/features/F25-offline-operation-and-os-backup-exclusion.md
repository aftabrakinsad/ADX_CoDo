# F25: Offline operation and OS-backup exclusion

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Keeps the vault off the network and out of OS backups.

## Behaviour and workflow

- App Sandbox with no network entitlement (OS-enforced).
- Vault folder and file flagged excluded from backup (re-applied after every save); folder 0700, file 0600.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

—

## Interfaces and trust boundary

`SecretVault.entitlements`, `FileProtection`, `VaultEngine.didWriteVaultFile`.

## Security: threats and controls

T6, T12; ADR-013, ADR-017. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testBackupExclusion`
- `testFilePermissionsAreOwnerOnly`
- PLATFORM-01 manual network check

## Accessibility and performance

—

## Known limitations

Exclusion is advisory to the OS.

## Code

`PlatformSecurity.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
