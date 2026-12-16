# F01: First-run onboarding and security preflight

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Gets a new user to a working, recoverable vault, and refuses to start on a Mac that can't enforce the security model.

## Behaviour and workflow

- Welcome screen explains what the vault is and what it doesn't do.
- Preflight shows: Touch ID or Face ID available and enrolled; app team-signed; no network access.
- 'Create a new vault' is disabled unless biometrics are available (strict biometric decision).
- 'Restore from a backup…' is offered from the first screen.

## Platforms

macOS 14+ on Apple silicon with Touch ID; iPhone and iPad (iOS/iPadOS 17+) with Face ID or Touch ID.

## Data and validation

No input other than navigation.

## Interfaces and trust boundary

UI only; calls `BiometryStatus.current()` and `SigningInfo.current()` (no secrets).

## Security: threats and controls

Prevents creating a vault the Keychain can't protect (unsigned build → errSecMissingEntitlement). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Touch ID missing/unenrolled → explanation, creation disabled. Unsigned build → warning with link to docs/guides/building.md.

## Acceptance tests

- Manual: launch on a Mac without enrolled fingers → creation disabled.
- MAC-P01 preflight.

## Accessibility and performance

Keyboard: default buttons; VoiceOver labels on status lines.

## Known limitations

Bypassing preflight is not possible from the UI, but preflight is advisory — the Keychain is the real enforcement.

## Code

`App/Shared/OnboardingViews.swift` (`OnboardingView`), `SecretVaultApple/BiometricKeyStore.swift` (`BiometryStatus`)

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-13 — iPhone/iPad app; wording made device-neutral ("this Mac" → this device).
- 2026-12-15 — welcome screen links to *Privacy, licence and credits* (F30), readable before a vault exists.
