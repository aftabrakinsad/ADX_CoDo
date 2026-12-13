# F26: Cross-platform UI and accessibility

**Status:** Implemented · automated tests pass on M4 (2026-12-12, [evidence](../testing/evidence/2026-12-12-1237666/README.md)) · Touch ID hardware tests pending

## Purpose

Defines what runs where and how accessible it is.

## Behaviour and workflow

- macOS SwiftUI app with standard controls, SF Symbols, Dynamic Type-friendly fonts, keyboard shortcuts.
- The Swift package declares iOS 17 so iPhone/iPad apps can reuse the core later.

## Platforms

macOS built. iOS/iPadOS: core compiles by design; no app target; not validated.

## Data and validation

—

## Interfaces and trust boundary

—

## Security: threats and controls

— (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- Manual VoiceOver pass (release checklist).

## Accessibility and performance

Standard SwiftUI accessibility; text labels on all icon buttons.

## Known limitations

No iPhone/iPad app yet (F28).

## Code

`Package.swift`, `App/`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
