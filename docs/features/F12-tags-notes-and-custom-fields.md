# F12: Tags, notes and custom fields

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Organises items and holds extra values.

## Behaviour and workflow

- Comma-separated tags (sidebar lists them).
- Free-text notes on every item.
- Custom fields with label, value and a Hidden switch; hidden ones behave like secrets.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

≤ 32 tags (≤ 64 bytes, unique, single-line); ≤ 64 custom fields (label ≤ 128 bytes, value ≤ 64 KiB).

## Interfaces and trust boundary

`VaultRecord.tags/notes/customFields`.

## Security: threats and controls

Everything encrypted, including tag names (SEC-01). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Duplicate/blank tags rejected.

## Acceptance tests

- `testValidationRejectsInvalidRecords`
- `testSearchCoversMetadataNotSecrets`

## Accessibility and performance

—

## Known limitations

Tags are trimmed of surrounding spaces when parsed from the comma list (they are labels, not secrets).

## Code

`RecordEditor.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
