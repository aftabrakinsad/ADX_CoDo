# Key lifecycle

| Event | Behaviour | Code |
|---|---|---|
| First launch | Preflight: Touch ID available and enrolled; app team-signed; Data Protection Keychain writable (diagnostics MAC-P01) | `OnboardingView`, `SecurityProofOfConcept.p01Preflight` |
| Vault creation | New vault ID (16 random bytes) and VRK (32 random bytes); `SecItemAdd` generation 1 (never overwrites); vault file written atomically; if the write fails the new Keychain item is deleted | `VaultEngine.createVault` |
| Unlock | Read header → request generation *g* item → Keychain shows Touch ID → VRK returned → full verification of file | `VaultEngine.unlock` |
| Lock | Engine drops the `LocalVault` (keys, records); UI clears revealed values and our clipboard item | `VaultEngine.lock`, `AppModel.lock` |
| Sensitive operation | VRK fetched again and compared (constant time) | `VaultEngine.authorize` |
| Biometric enrollment change | Item becomes unreadable (`errSecItemNotFound`) → `recoveryRequired` | `BiometricKeyStore.loadItem` |
| Backup | Re-enter phrase → verifier check → Touch ID → snapshot → Argon2id + HKDF backup key → write → read back → decrypt → compare → mark exported | `AppModel.exportBackup` |
| Restore | Decrypt backup → new vault ID + VRK + Keychain item → staged file verified → old file renamed aside → activated | `VaultEngine.restoreFromBackup` |
| Key rotation | Touch ID → store generation *g+1* → re-encrypt every record and the manifest (fresh nonces) → atomic write with new header → delete generation *g* | `VaultEngine.rotateKey` |
| Interrupted rotation | Header still names *g* (old key present) or *g+1* (new key present). A stale *g+1* item is deleted before the next rotation | same |
| Vault destruction | Touch ID → delete Keychain item and `vault.svdb` | `VaultEngine.destroyVault` |

Not claimed

* The VRK is not a Secure Enclave key; it is a Keychain secret released after Enclave-backed biometric matching.
* Deleting files on an SSD does not guarantee physical erasure. Destroying the key makes remaining ciphertext unreadable.
* Old backups keep secrets that were later deleted; the app cannot reach them.
