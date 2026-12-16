# Fingerprint-change re-link: real-device check (ADR-021, MAC-P07)

**Date:** 2026-12-15. **Device:** MacBook Air (M4), macOS 27.2.1. **Build:** Release 10d2a86, then 0.3.0 (83481e2).
**Done by:** the owner, on their own vault. Claude read the app's `com.rakinsadaftab.secretvault:auth`
log, which records step names and OSStatus / LAError codes only; there's no vault content in it.

## Steps

1. Turned on fingerprint-change protection in the app (Touch ID, then the recovery phrase).
2. Added a new fingerprint in System Settings → Touch ID & Password.
3. Opened Secret Vault.

## Observed

| Time (MST) | Log line | Meaning |
|---|---|---|
| 18:30:54 | `keychain: in-window evaluation failed, LAError -1` | After the enrollment change, macOS refused the biometric check itself |
| 18:30:55 | `unlock: failed: The vault key is unavailable on this device…` | Treated as "key gone" because the stored enrollment marker no longer matched (ADR-021 §2), not as a retryable failure |
| — | Owner saw the "Touch ID on this Mac has changed" screen and entered the recovery phrase | |
| 18:32:06 | `keychain: stored new vault key, OSStatus 0` | Re-linked under a new key generation, bound to the new enrollment |
| 18:32:08 | `request finished, OSStatus 0` → `unlock: unlocked` | Normal Touch ID unlock with the new key; owner confirmed nothing was lost |

## Result

**Pass.** After the enrollment change the vault could not be opened by any fingerprint until the
recovery phrase was entered. The phrase then restored access with a new key and no data lost.

**Finding:** on this macOS version the failure shows up as `LAError.authenticationFailed (-1)`
during the in-window check, not as `errSecItemNotFound` from the Keychain. Only the enrollment
marker turned it into the recovery screen. Without the marker the app would have shown a
repeating "authentication failed". The original MAC-P07 expectation (`errSecItemNotFound`) is
therefore not how this OS reports it. The behaviour that matters (no access without the phrase) holds.

**Follow-up for the owner:** remove the test fingerprint if it isn't wanted. Secret Vault will then
ask for the phrase once more, which is expected.
