# F30: About, privacy and legal notices

**Status:** Implemented · tests and builds pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.4.0/README.md))

## Purpose

Tells the person using the app, inside the app, what it does with their data, what it promises and
doesn't promise, under which licence it is offered, and whose work it builds on.

## Behaviour and workflow

- **Settings → About → About & Legal** opens the page, and the row beneath it shows the version.
- On the welcome screen, **Privacy, licence and credits** opens the same page as a sheet, so it can be read
  before a vault is created.
- The page has six sections:
  1. App name, version (build) and a one-line description.
  2. **Privacy**: no account or tracking; no internet access; everything on this device, encrypted, released
     only by Touch ID / Face ID; biometrics never reach the app; backups go only where you save them. Then a
     link to the full privacy policy.
  3. **No warranty**: the "as is" notice, and the user's responsibility for the recovery phrase and backups,
     in plain words.
  4. **Licence**: MIT, copyright, and the full licence text in a disclosure group (selectable).
  5. **Third-party software**: Argon2 reference implementation (CC0 1.0) and EFF Large Wordlist
     (CC BY 3.0 US), each with a link to its licence.
  6. **Source and security**: the repository, how to report a security problem, and a note that links open
     in the browser while the app itself stays offline.
- No acceptance step: the app never asks the user to agree to terms (ADR-024).

## Platforms

macOS 14+, iOS/iPadOS 17+ (one shared view, `AboutLegalView`).

## Data and validation

Static text only. The version comes from the bundle's `CFBundleShortVersionString` and `CFBundleVersion`.
Nothing is read from or written to the vault.

## Interfaces and trust boundary

`AboutLegalView(standalone:)`, `AppInfo`, `LegalText`. `ActiveSheet.about` exists for the demo screen
`about`. Links are SwiftUI `Link`s handled by the system; no network entitlement is added.

## Security: threats and controls

No vault access, so no authentication is needed and nothing can leak from it. The privacy claims are part of
the security posture: they rely on ADR-017 (no network), ADR-013 (no OS backups), ADR-023 §3 (no content in
prompt texts or logs) and ADR-015 (Keychain-enforced biometrics). A change to any of those must update this
page and `PRIVACY.md`.

## Errors, cancellation and recovery

None; the page is read-only. If no browser is available, the links do nothing.

## Acceptance tests

- macOS demo screens `about` at 380 × 700 and 720 × 760, `settings` and `onboarding` at 380 × 700: nothing
  truncated or overlapping, licence text wraps.
- iPhone/iPad app builds with the page (iOS Simulator).
- Manual: links open the browser; the page opens from the welcome screen without a vault.

## Accessibility and performance

Plain `Form` sections with Dynamic Type text that wraps; no fixed heights. The licence is collapsed by
default so the page stays short for VoiceOver users.

## Known limitations

The links point to the GitHub repository; if the repository is private they won't open for other people.
The wording is not legal advice (ADR-024).

## Code

`App/Shared/AboutViews.swift`, `App/Shared/SettingsViews.swift` (About section),
`App/Shared/OnboardingViews.swift` (welcome link), `App/Shared/MainViews.swift` (sheet),
`App/macOS/Info.plist` (`NSHumanReadableCopyright`), `PRIVACY.md`, `SECURITY.md`.

## Change history

- 2026-12-15: first implementation for 0.4.0 (ADR-024).
