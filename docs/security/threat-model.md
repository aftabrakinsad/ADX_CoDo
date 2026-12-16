# Threat model (STRIDE)

Assets: stored secrets and metadata; the VRK; backup files; the recovery phrase; vault availability.
Actors: thief with the device; someone who knows the device password; person with brief access to an
unlocked vault; malware running as the user; someone holding a backup or vault file; a malicious or
corrupted backup/vault file; a compromised dependency.

| # | STRIDE | Threat | Controls | Residual |
|---|---|---|---|---|
| T1 | Spoofing | Unlock without the owner's biometrics | Keychain ACL `.biometryCurrentSet`; no password fallback in the prompt; single state-machine route to Unlocked (ADR-015) | Biometric spoofing attacks on the sensor are out of scope |
| T2 | Spoofing | Someone who knows the device password adds their own fingerprint or face | Enrollment change invalidates the key (MAC-P07, verified on hardware 2026-12-15); the app detects the change with an enrollment marker and requires the **recovery phrase** to re-link, under a brand-new key (ADR-021) | Attacker who also knows the recovery phrase |
| T3 | Tampering | Modify, substitute, add or remove records on disk | AEAD with bound AAD; authenticated manifest with per-record digests | Whole-file rollback undetected (ADR-010) |
| T4 | Tampering | Crafted backup to corrupt the vault | Preflight checks, authenticate-then-parse, strict CBOR, full validation, preview, atomic commit | — |
| T5 | Repudiation | Sensitive operation without a trace | Encrypted audit events (export, import, purge, rotation, settings, drill) | Local log; not tamper-proof against the owner |
| T6 | Info disclosure | Stolen Mac / disk image / Time Machine copy | Encryption at rest; device-only non-migratable key; backup exclusion | Attacker who can unlock the Mac *and* pass Touch ID |
| T7 | Info disclosure | Backup file or vault file leaked (cloud, email, copied disk) | Backups: Argon2id 64 MiB/3 + ~77.5-bit phrase. Vault file's re-link section: Argon2id 256 MiB/3 + the same phrase (ADR-021) | Offline guessing has no rate limit; phrase must stay random and secret |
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

| T18 | Info disclosure | Recovery phrase captured when typed on a compromised device during re-link | The fingerprint-change screen warns first: if the change wasn't you, don't type the phrase on this device; restore on a trusted one (ADR-021) | Keylogging malware on a device where the owner types the phrase anyway |
| T19 | Tampering | Someone with brief access to an unlocked vault edits or deletes items, or browses diagnostics | Every edit, Trash move, permanent delete, export, settings change, Security Diagnostics and Developer Tools need a fresh biometric check, enforced in the engine (ADR-020) | Reveal and copy may reuse a check within the grace window (0–300 s, default 30) |
| T20 | Info disclosure | Vault content leaks through system logs | Biometric prompt reasons are generic ("edit an item"); the app's own log records step names and status codes only (ADR-023) | — |
| T21 | Denial of service | Biometric prompt opens where the user can't see it (another Space, behind a full-screen app), so the vault seems impossible to open | On the Mac the request is shown inside the window (`LAAuthenticationView`) (ADR-023) | Older builds before 0.2 |

Out of scope: a fully compromised OS or kernel; coercion of the owner; hardware attacks on the Secure Enclave.
