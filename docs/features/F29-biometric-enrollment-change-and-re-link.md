# F29: Biometric enrollment change and re-link

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · verified on hardware with a real fingerprint change ([evidence](../testing/evidence/2026-12-15-fingerprint-change/README.md))

## Purpose

Keeps a changed fingerprint or Face ID enrollment from opening the vault, while letting the owner
continue with nothing lost, by proving ownership with the recovery phrase instead of a backup file.

## Behaviour and workflow

- After an enrollment change the vault key no longer works. The vault stays locked and nothing in it changes.
- The app says what happened ("Touch ID on this Mac has changed", with the time it noticed) and shows the **warning first**: if you didn't make the change, someone may know your device password, so don't enter your recovery phrase on this device; change the password and restore your backup on a device you trust.
- Under **If it was you**, the owner enters the six-word phrase and presses **Confirm It's Me**.
- With the right phrase the vault is fully verified, given a brand-new key bound to the current enrollment, and locked; the next step is a normal Touch ID / Face ID unlock. Two events are added to the encrypted history: *change noticed* (with its time) and *change confirmed with recovery phrase*.
- **Restore from backup instead…** stays available as a second path.
- Vaults created before this feature show a banner and a Settings entry, **Turn On…**: Touch ID, then the vault's own phrase, then a key rotation that adds the re-link section.

## Platforms

macOS 14+, iOS/iPadOS 17+.

## Data and validation

Re-link section in `vault.svdb` (SV-LOCAL-1 §8): KDF profile 2 (Argon2id 256 MiB, t = 3, p = 4), 16-byte salt, the re-link key wrapped under the phrase-derived key, the VRK wrapped under the re-link key, and a 0- or 32-byte enrollment marker. The manifest holds the same re-link key; the two must agree and must unwrap to the VRK in use on every open.

## Interfaces and trust boundary

`VaultEngine.rebindStatus`, `rebindWithPhrase(_:)`, `enableRebind(phrase:)`, `rebindEnabled`, `keyLostNoticedAt`; `RebindSection`; `RebindThrottle`; `VaultKeyStore.biometryStateHash()` (`BiometricKeyStore`: SHA-256 of the LocalAuthentication domain state).

## Security: threats and controls

T2, T7, T18; ADR-021. The device password is deliberately **not** accepted: the attacker in this scenario already knows it. (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

- Wrong phrase → refused, nothing changes. After three wrong tries each attempt waits longer: 30 s, then doubling up to 1 hour.
- Re-link section damaged or not matching the vault → integrity error; restore from a backup.
- Vault without a re-link section → only backup restore is offered.
- On macOS 27.2.1 the change arrives as `LAError.authenticationFailed`; a changed enrollment marker turns it into the re-link screen instead of a repeating failure.

## Acceptance tests

- `testNewVaultsCanBeRelinkedWithThePhraseAfterAFingerprintChange`
- `testWrongPhrasesAreSlowedDown`
- `testKeyRotationKeepsTheRelinkWorking`
- `testOlderVaultsTurnTheRelinkOnWithTheirOwnPhrase`
- `testTamperedRelinkSectionIsAnIntegrityError`
- Real enrollment change on an M4 MacBook Air: [evidence](../testing/evidence/2026-12-15-fingerprint-change/README.md)

## Accessibility and performance

The warning and the phrase entry are plain text in one scrolling column; they fit a 380 × 440 window. One phrase check costs about 4 × the 68 ms backup KDF (256 MiB Argon2id).

## Known limitations

Residual risks 1, 7, 14, 15, 16. The slow-down counter can be reset by anyone who can modify the app's folder.

## Code

`Sources/SecretVaultCore/Local/Rebind.swift`, `Local/LocalVault.swift`, `Session/VaultEngine.swift`, `Session/RebindThrottle.swift`, `Sources/SecretVaultApple/BiometricKeyStore.swift`, `App/Shared/OnboardingViews.swift` (`RelinkPanel`, `EnableRelinkSheet`), `App/Shared/MainViews.swift` (`RelinkBanner`)

## Change history

- 2026-12-15 — first implementation (ADR-021); verified with a real fingerprint change.
