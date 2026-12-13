# Threat model (STRIDE)

Assets: stored secrets and metadata; the VRK; backup files; the recovery phrase; vault availability.
Actors: thief with the Mac; person with brief access to an unlocked Mac; malware running as the user;
someone holding a backup file; a malicious or corrupted backup/vault file; a compromised dependency.

| # | STRIDE | Threat | Controls | Residual |
|---|---|---|---|---|
| T1 | Spoofing | Unlock without the owner's biometrics | Keychain ACL `.biometryCurrentSet`; no password fallback in the prompt; single state-machine route to Unlocked (ADR-015) | Biometric spoofing attacks on the sensor are out of scope |
| T2 | Spoofing | Someone adds their fingerprint to the Mac | Enrollment change invalidates the key (MAC-P07); vault becomes unreadable until restored | Attacker who knows the Mac password and the recovery phrase plus a backup can restore |
| T3 | Tampering | Modify, substitute, add or remove records on disk | AEAD with bound AAD; authenticated manifest with per-record digests | Whole-file rollback undetected (ADR-010) |
| T4 | Tampering | Crafted backup to corrupt the vault | Preflight checks, authenticate-then-parse, strict CBOR, full validation, preview, atomic commit | — |
| T5 | Repudiation | Sensitive operation without a trace | Encrypted audit events (export, import, purge, rotation, settings, drill) | Local log; not tamper-proof against the owner |
| T6 | Info disclosure | Stolen Mac / disk image / Time Machine copy | Encryption at rest; device-only non-migratable key; backup exclusion | Attacker who can unlock the Mac *and* pass Touch ID |
| T7 | Info disclosure | Backup file leaked (cloud, email) | Argon2id 64 MiB/3 + ~77.5-bit phrase | Offline guessing has no rate limit; phrase must stay secret |
| T8 | Info disclosure | Shoulder-surfing / screenshots / screen sharing | Concealed by default; reveal needs Touch ID; auto-hide after 30 s; window `sharingType = .none`; lock on deactivate | Physical camera; OS-level capture by privileged malware |
| T9 | Info disclosure | Clipboard snooping / Universal Clipboard | Copy off by default; concealed/transient markers; owned-only clearing | Data already read or synced before clearing |
| T10 | Info disclosure | Keylogging while typing secrets | SecureField / Secure Event Input in editors and phrase fields | Kernel-level or accessibility-privileged malware |
| T11 | Info disclosure | Memory inspection while unlocked | Lock clears references; minimal plaintext lifetime | Swift/Foundation copies cannot be zeroised; root malware |
| T12 | Info disclosure | Network exfiltration by the app or a dependency | App Sandbox without network entitlement; no third-party Swift dependencies | — |
| T13 | Denial of service | Oversized or malicious file exhausts CPU/memory | Size limits before reading; fixed KDF profiles; depth/count limits | — |
| T14 | Denial of service | Loss of device or key → loss of secrets | Encrypted backups, freshness reminders, recovery drills, restore flow | Backups older than the last change; lost phrase |
| T15 | Denial of service | Crash during save corrupts the vault | Atomic temp-file + fsync + rename; memory unchanged on failure | Hardware/filesystem faults |
| T16 | Elevation | Compromised build tool or vendored code | Vendored Argon2 pinned to commit and checked against RFC vectors; independent reference implementation | Compromised Xcode/toolchain |
| T17 | Elevation | Another app reads the Keychain item | Data Protection Keychain access group bound to the team ID | Same-team apps; signing key compromise |

Out of scope: a fully compromised OS or kernel; coercion of the owner; hardware attacks on the Secure Enclave.
