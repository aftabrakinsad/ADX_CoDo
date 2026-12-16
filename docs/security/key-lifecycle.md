# Key lifecycle

| Event | Behaviour | Code |
|---|---|---|
| First launch | Preflight: Touch ID / Face ID available and enrolled; app team-signed; Data Protection Keychain writable (self-test MAC-P01) | `OnboardingView`, `SecurityProofOfConcept.p01Preflight` |
| Vault creation | New vault ID (16 random bytes) and VRK (32 random bytes); `SecItemAdd` generation 1 (never overwrites); re-link section made from the phrase (random re-link key, Argon2id 256 MiB); vault file written atomically; if the write fails the new Keychain item is deleted | `VaultEngine.createVault`, `RebindSection.make` |
| Unlock | Read header → request generation *g* item → Touch ID / Face ID (in-window on the Mac) → VRK returned → full verification of file, including the re-link section | `VaultEngine.unlock` |
| Lock | Engine drops the `LocalVault` (keys, records); UI clears revealed values and our clipboard item | `VaultEngine.lock`, `AppModel.lock` |
| Sensitive operation | VRK fetched again and compared (constant time) | `VaultEngine.authorize` |
| Edit | Fresh biometric check → one-time grant for one item (15 min) → consumed by the save | `VaultEngine.authorizeEdit`, `save` |
| Biometric enrollment change | Item becomes unusable (`errSecItemNotFound`, or `LAError -1` with a changed enrollment marker) → `recoveryRequired` | `BiometricKeyStore.loadItem`, `VaultEngine.unlock` |
| Re-link (recovery phrase) | Phrase → Argon2id 256 MiB → HKDF KEK → re-link key → VRK → full verification → phrase verifier → new VRK as generation *g+1* bound to the current enrollment → old item deleted → locked. Wrong phrases: 3 free tries, then 30 s doubling to 1 h | `VaultEngine.rebindWithPhrase` |
| Turn on re-link (older vaults) | Fresh biometric check → phrase verified against the manifest verifier → re-link section added during a key rotation | `VaultEngine.enableRebind` |
| Backup | Re-enter phrase → verifier check → Touch ID → snapshot → Argon2id + HKDF backup key → write → read back → decrypt → compare → mark exported | `AppModel.exportBackup` |
| Restore | Decrypt backup → new vault ID + VRK + Keychain item → staged file verified → old file renamed aside → activated | `VaultEngine.restoreFromBackup` |
| Key rotation | Touch ID → store generation *g+1* → re-encrypt every record and the manifest (fresh nonces) → re-seal the re-link key wrap → atomic write with new header → delete generation *g* | `VaultEngine.rotateKey` |
| Interrupted rotation | Header still names *g* (old key present) or *g+1* (new key present). A stale *g+1* item is deleted before the next rotation | same |
| Vault destruction | Touch ID → delete Keychain item and `vault.svdb` | `VaultEngine.destroyVault` |

Not claimed

* The VRK is not a Secure Enclave key; it is a Keychain secret released after Enclave-backed biometric matching.
* Deleting files on an SSD does not guarantee physical erasure. Destroying the key makes remaining ciphertext unreadable.
* Old backups keep secrets that were later deleted; the app cannot reach them.
