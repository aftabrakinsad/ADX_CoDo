# Architecture decision records

| ADR | Decision | Status |
|---|---|---|
| [ADR-001](ADR-001.md) | App shell: SwiftUI (supersedes React Native) | Accepted — revised 2026-12-12 |
| [ADR-002](ADR-002.md) | Vault root key in the Data Protection Keychain, bound to the current biometric set | Accepted — MAC-P01 and P07 verified on hardware 2026-12-15; P10 to re-run |
| [ADR-003](ADR-003.md) | Random 256-bit vault root key | Accepted |
| [ADR-004](ADR-004.md) | AES-256-GCM with HKDF-SHA-256 key separation | Accepted |
| [ADR-005](ADR-005.md) | Independently encrypted portable backups | Accepted |
| [ADR-006](ADR-006.md) | Six-word recovery phrase from the EFF large wordlist | Accepted |
| [ADR-007](ADR-007.md) | Reuse one phrase; re-enter it for every export | Accepted |
| [ADR-008](ADR-008.md) | Argon2id profile 1: 64 MiB, 3 passes, 4 lanes | Accepted — benchmarked 2026-12-12 (median 68.4 ms on M4) |
| [ADR-009](ADR-009.md) | Restricted deterministic CBOR | Accepted |
| [ADR-010](ADR-010.md) | Authenticated manifest; whole-file rollback is a documented limitation | Accepted |
| [ADR-011](ADR-011.md) | Transactional import with explicit conflict resolution | Accepted |
| [ADR-012](ADR-012.md) | macOS clipboard: opt-in, marked concealed, cleared only if still ours | Accepted |
| [ADR-013](ADR-013.md) | Explicit backups, not OS backups | Accepted |
| [ADR-014](ADR-014.md) | Stable team signing identity and Keychain entitlement | Accepted — verification pending (MAC-P11) |
| [ADR-015](ADR-015.md) | Keychain-enforced biometrics, never UI-only gating | Mandatory |
| [ADR-016](ADR-016.md) | Phrase verifier independent of the VRK; key generations | Accepted — added during implementation |
| [ADR-017](ADR-017.md) | App Sandbox without network entitlements | Accepted — added during implementation |
| [ADR-018](ADR-018.md) | Vendored Argon2 reference implementation | Accepted — added during implementation |
| [ADR-019](ADR-019.md) | Single-file vault replaced atomically | Accepted — added during implementation |
| [ADR-020](ADR-020.md) | Every edit and every delete needs a fresh biometric check | Accepted |
| [ADR-021](ADR-021.md) | Confirm a fingerprint / Face ID change with the recovery phrase | Accepted |
| [ADR-022](ADR-022.md) | Layout follows the space available, not the device type | Accepted |
| [ADR-023](ADR-023.md) | Where and when the biometric request appears | Accepted |
| [ADR-024](ADR-024.md) | Legal notices inside the app, without an acceptance gate | Accepted |
