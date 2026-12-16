# F05: Vault home and navigation

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Lets the user find any item quickly once unlocked.

## Behaviour and workflow

- The layout follows the space available (ADR-022):
  - Mac, 900 pt and wider: sidebar (All, six types with counts, tags, Trash, Backup actions, Settings), item list, detail.
  - Mac, 620–900 pt: item list and detail; the sidebar's contents move into a **Vault** menu in the toolbar.
  - Mac, below 620 pt (down to the 380 × 440 minimum): one column; choosing an item pushes its details with a Back button.
  - iPhone and iPad: item list and detail (side by side when there's room), with the Vault menu; search sits in the navigation bar.
- Toolbar: New Item menu (all six types), Lock.
- Banners at the top of the list: unbacked changes (F22), and "turn on fingerprint-change protection" for vaults made before F29.
- Vault ▸ Lock Now (⌃⌘L).
- Opens filling the screen (menu bar and Dock stay visible) on every launch.

## Platforms

macOS 14+ (window from 380 × 440 to full screen), iOS/iPadOS 17+ (every iPhone and iPad size, portrait and landscape).

## Data and validation

—

## Interfaces and trust boundary

`MainView`, `Sidebar`, `ItemList` read the model's decrypted records (native memory only).

## Security: threats and controls

Plaintext only in app memory while unlocked (T11). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Empty states for no items, no matches, empty Trash.

## Acceptance tests

- Layout review at every breakpoint and device size, sample data only: [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)
- Manual UI walkthrough (release checklist).

## Accessibility and performance

Full keyboard navigation of lists; SF Symbols with labels.

## Known limitations

Single window.

## Code

`App/Shared/MainViews.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-13 — iPhone/iPad layout with a Vault menu; floating search bar replaced by a navigation-bar search field.
- 2026-12-14 — Mac layout switches between one, two and three columns by width; opens filling the screen.
