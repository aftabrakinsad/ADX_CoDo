# Secret Vault — Security architecture (0.3)

Scope: personal, offline secrets vault for macOS (Apple silicon, Touch ID), iPhone and iPad (Face ID
or Touch ID). The Mac app is used on hardware; the iPhone/iPad app is built and Simulator-reviewed
but not yet hardware-tested (F26). This document is the implementation contract; the original
planning record (rounds 1–5, Oct 2026) is summarised in the ADRs.

## Components

```
┌────────────────────────── Secret Vault.app (SwiftUI, App Sandbox, no network) ──────────────────────────┐
│ Views: Onboarding · Locked (+ in-window Touch ID) · Main (1–3 columns) · Editor · Export/Import/Drill   │
│        Settings · Diagnostics · Developer Tools (Mac) · Fingerprint-change re-link                      │
│                     │ @MainActor AppModel — single serial engine queue, publishes state                   │
│ ┌───────────────────▼─────────────────────────────┐   ┌──────────────── SecretVaultApple ──────────────┐ │
│ │ SecretVaultCore                                  │   │ BiometricKeyStore (Keychain, .biometryCurrentSet)│ │
│ │  VaultEngine ── AuthStateMachine                 │◄──┤ SecureClipboard · FileProtection · SigningInfo  │ │
│ │  LocalVault (SV-LOCAL-1) · Manifest · Rebind     │   │ SecurityProofOfConcept (MAC-P01…12)            │ │
│ │  BackupFormat (SV-BACKUP-1) · ImportPlanner      │   └─────────────────────────────────────────────────┘ │
│ │  RecordCodec/Validator · CBOR · TOTP · Phrase    │                                                       │
│ │  Crypto: CryptoKit AES-GCM/HKDF/HMAC · CArgon2   │                                                       │
│ └──────────────────────────────────────────────────┘                                                       │
└─────────────┬────────────────────────────────────────────────┬────────────────────────────────────────────┘
              │ atomic rename, 0600, excluded from backup        │ SecItemAdd / SecItemCopyMatching
     vault.svdb (Application Support, sandbox container)    Data Protection Keychain (device-only)
              │
     .svbackup files — only via user-chosen Open/Save panels
```

## Trust boundaries

1. **App ↔ OS Keychain.** The VRK leaves the Keychain only after the system's biometric check
   (ADR-002, ADR-015). The app never decides on its own that a user is authenticated. On the Mac the
   check is evaluated in-window and then presented to the Keychain, which still enforces the item's
   ACL (ADR-023). After an enrollment change only the recovery phrase can re-link the vault (ADR-021).
2. **App ↔ files.** `vault.svdb` and every backup are untrusted input on read: strict parsers, size
   limits before allocation, authentication before interpretation, validation after decoding.
3. **App ↔ other processes.** Window excluded from screen capture (`sharingType = .none`);
   Secure Event Input while editing secrets; clipboard opt-in with concealed markers.
4. **App ↔ network.** None: the sandbox has no network entitlement (ADR-017).

There is no JavaScript runtime and no third-party Swift dependency. The only vendored code is the
Argon2 reference implementation.

## Data at rest

| Data | Where | Protection |
|---|---|---|
| VRK | Keychain | device-only, non-sync, biometry-current-set ACL |
| Re-link section (re-link key wrapped by Argon2id(phrase); VRK wrapped by the re-link key; enrollment marker) | `vault.svdb`, after the header | AES-256-GCM; Argon2id 256 MiB; authenticated; checked against the VRK on every open (ADR-021) |
| Records (all fields incl. titles, tags, timestamps) | `vault.svdb` | AES-256-GCM, per-record HKDF key, AAD binds vault/header/record ID |
| Inventory, settings, audit events, phrase verifier, re-link key | `vault.svdb` manifest | AES-256-GCM under manifest key |
| Visible metadata | `vault.svdb` header + envelopes | magic, version, flags, key generation, vault ID, record IDs, ciphertext sizes, record count, re-link KDF profile and salt, enrollment marker |
| Backups | user-chosen location | Argon2id(phrase) → HKDF → AES-256-GCM, authenticated header |
| Recovery phrase | user's paper copy | never stored digitally by the app |
| PoC evidence | `poc-evidence.json` | contains outcomes and a SHA-256 fingerprint of a *synthetic* key only |

## Data in use

Unlocked, the engine holds decrypted records in memory so search works without a plaintext index.
Lock (manual, idle, deactivate, sleep, screen lock) drops the engine's references, clears revealed
state and our clipboard item. Swift strings cannot be reliably zeroised; see residual risks.

## Security invariants (release-blocking)

| ID | Invariant | Evidence |
|---|---|---|
| SEC-01 | Every persistent secret and sensitive metadata field is encrypted | `testNoPlaintextOnDisk` |
| SEC-02 | Ciphertext is authenticated before use | `testEveryByteTamperIsDetected`, `testAEADRejectsEverySingleBitFlip` |
| SEC-03 | Normal access requires a Keychain biometric operation | ADR-015, MAC-P03–P06 |
| SEC-03a | Every edit, delete and sensitive view needs a fresh biometric check | ADR-020, `testEveryEditNeedsAFreshBiometricCheck`, `testDeletingAlwaysNeedsAFreshBiometricCheck`, `testDiagnosticsAlwaysNeedAFreshBiometricCheck` |
| SEC-03b | A biometric enrollment change never grants access without the recovery phrase | ADR-021, `testNewVaultsCanBeRelinkedWithThePhraseAfterAFingerprintChange`, hardware evidence 2026-12-15 |
| SEC-04 | Device keys never sync or migrate | MAC-P10 |
| SEC-05 | A backup restores without the original device | `testBindingInvalidationLeadsToRecovery`, BACKUP-01 drill |
| SEC-06 | No plaintext in logs/diagnostics/state stores | no logging of record data; generic biometric prompt reasons (ADR-023); diagnostics show metadata only |
| SEC-07 | Lock clears application-controlled sensitive state as far as possible | `AppModel.refresh`, AUTH-04 |
| SEC-08 | Import is authenticated, validated, transactional | `testImportMergeIsAtomicAndVerified` |
| SEC-09 | No imported record silently overwrites | `testPlanStatusesAndResolutions` |
| SEC-10 | Copy is explicit with strongest available protections | `testClipboardClearsOnlyOwnContent` |
| SEC-11 | No application-initiated network traffic | sandbox entitlements (ADR-017), PLATFORM-01 |
| SEC-12 | Values round-trip byte-exact | `testByteExactRoundTrip`, fixture tests |
| SEC-13 | Unsupported formats and unsafe parameters fail closed | `testPreflightRejectsBeforeKeyDerivation`, `testNewerFormatRejectedWithoutModification` |
| SEC-14 | Every release passes the regression suite on real hardware | release checklist |

See also: [threat model](../security/threat-model.md), [state machine](../security/state-machine.md),
[key lifecycle](../security/key-lifecycle.md), [residual risks](../security/residual-risks.md),
[SV-LOCAL-1](../protocol/SV-LOCAL-1.md), [SV-BACKUP-1](../protocol/SV-BACKUP-1.md).
