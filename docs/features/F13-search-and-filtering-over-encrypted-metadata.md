# F13: Search and filtering over encrypted metadata

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Finds items without a plaintext index.

## Behaviour and workflow

- Search titles, notes, tags, usernames, websites, providers, environments, issuers, accounts and visible custom-field labels.
- Secret values (passwords, keys, codes, seeds, concealed fields) are never searched.
- Filter by type, tag or Trash.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

—

## Interfaces and trust boundary

In-memory search over decrypted records after unlock (`VaultEngine.search`, `AppModel.visibleRecords`).

## Security: threats and controls

No index on disk (SEC-01). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testSearchCoversMetadataNotSecrets`

## Accessibility and performance

Instant for thousands of items.

## Known limitations

Substring match only.

## Code

`VaultEngine.swift`, `AppModel.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
