# F05: Vault home and navigation

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Lets the user find any item quickly once unlocked.

## Behaviour and workflow

- Three-column layout: sidebar (All, six types with counts, tags, Trash, Backup actions, Settings), item list, detail.
- Toolbar: New Item menu (all six types), Lock.
- Backup reminder banner across the top when changes aren't backed up (F22).
- Vault ▸ Lock Now (⌃⌘L).

## Platforms

macOS; resizes down to 780×500.

## Data and validation

—

## Interfaces and trust boundary

`MainView`, `Sidebar`, `ItemList` read the model's decrypted records (native memory only).

## Security: threats and controls

Plaintext only in app memory while unlocked (T11). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Empty states for no items, no matches, empty Trash.

## Acceptance tests

- Manual UI walkthrough (release checklist).

## Accessibility and performance

Full keyboard navigation of lists; SF Symbols with labels.

## Known limitations

Single window.

## Code

`App/SecretVault/MainViews.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
