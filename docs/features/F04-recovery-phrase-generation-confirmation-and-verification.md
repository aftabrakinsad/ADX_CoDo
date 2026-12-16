# F04: Recovery phrase generation, confirmation and verification

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Gives the user the one secret that recovers everything, and makes sure they actually wrote it down.

## Behaviour and workflow

- Six words chosen uniformly from the EFF large list (~77.5 bits).
- Shown once in a numbered grid; window is excluded from screen capture.
- User confirms 'I wrote it down', then types 3 randomly chosen positions.
- Later entry accepts any case and spacing; unknown words are flagged as you type.
- An HMAC verifier (random key, inside the encrypted manifest) detects a wrong phrase before export.
- The phrase also confirms a fingerprint / Face ID change and re-links the vault without a backup file (F29).

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Exactly 6 words, each in the list.

## Interfaces and trust boundary

`RecoveryPhrase`, `Wordlist` (SHA-256 pinned), `LocalVault.phraseMatches`.

## Security: threats and controls

T7, T14. Phrase never stored; verifier unreadable without the VRK. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

Wrong phrase on export → 'That is not this vault's recovery phrase'. Wrong phrase on import/restore → 'wrong phrase or modified file'. Wrong phrase on the fingerprint-change screen → refused; after three wrong tries each attempt waits longer (30 s doubling to 1 h).

## Acceptance tests

- `RecoveryPhraseTests`
- `testExportRequiresThisVaultsPhrase`
- `testPhraseInputIsCaseAndSpacingInsensitive`

## Accessibility and performance

Phrase grid uses monospaced large text.

## Known limitations

Losing both the phrase and the device means permanent loss, by design. A fingerprint or Face ID change alone is recoverable with the phrase (F29).

## Code

`Recovery/RecoveryPhrase.swift`, `Recovery/EFFWordlist.swift`, `OnboardingViews.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-15 — phrase also used to confirm a biometric enrollment change (ADR-021).
