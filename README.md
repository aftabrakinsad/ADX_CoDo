# Secret Vault

A personal, offline secrets vault for macOS: passwords, API keys, 2FA recovery codes, SSH private
keys, secure notes and authenticator (TOTP) seeds, encrypted on your Mac and opened only with Touch ID.

> **Status: builds and installs on macOS 27.2; all 74 automated tests and the 100k fuzz gate pass; Touch ID hardware tests pending**
> Don't make it the only copy of critical secrets until the
> [release checklist](docs/guides/release-checklist.md) is complete.

## What it does

* **Strict Touch ID.** The vault key is a device-only Keychain item that only Touch ID can release.
  Your Mac password can't open the vault. Adding or removing a fingerprint retires the key, and you
  restore from a backup.
* **Everything encrypted.** That includes titles, tags and timestamps (AES-256-GCM, per-item keys,
  authenticated manifest), and every save is atomic.
* **Encrypted backups you control.** A six-word recovery phrase plus Argon2id protects them. A backup
  restores on any Mac without the original. Freshness reminders and recovery drills are built in.
* **Safe imports.** You see every change first and decide each conflict. Nothing is overwritten
  silently.
* **No network.** The App Sandbox has no network entitlement, and there are no analytics, accounts
  or third-party Swift dependencies.
* **Offline 2FA codes.** TOTP is supported (RFC 6238; SHA-1/256/512).
* **Careful handling.** There's an encrypted Trash (30 days), and clipboard copying is off by
  default and auto-clears. The vault locks on app switch, sleep and idle, and its window is hidden
  from screen capture.

## Repository layout

| Path | Contents |
|---|---|
| `Sources/SecretVaultCore` | Cryptography, formats (SV-LOCAL-1, SV-BACKUP-1), storage, import/merge, TOTP, recovery phrase, state machine, engine |
| `Sources/SecretVaultApple` | Touch ID Keychain key store, clipboard, file protection, MAC-P proof-of-concept harness |
| `Sources/CArgon2` | Vendored Argon2 reference implementation (PHC, CC0/Apache-2.0) |
| `App/` | SwiftUI macOS app (XcodeGen `project.yml`) |
| `Tests/` | Unit, known-answer, tamper, fuzz, crash-consistency and interop tests |
| `tools/reference` | Independent Python implementation of both file formats + fixture generator |
| `docs/` | Architecture, ADRs, protocols, threat model, test plan, 28 feature specs, guides |
| `legacy/electron-backup-codes` | The earlier Electron prototype (unencrypted; superseded) |

## Quick start

```bash
swift test                                    # automated tests
brew install xcodegen
cd App && SV_TEAM_ID=<your Team ID> xcodegen generate && open SecretVault.xcodeproj
```

Install a verified Release build into /Applications: `zsh scripts/install-release.sh <Team ID>`.

Full instructions: [docs/guides/building.md](docs/guides/building.md). Using it:
[user guide](docs/guides/user-guide.md). If something goes wrong: [recovery runbook](docs/guides/recovery-runbook.md).

## Documentation

* [Security architecture](docs/architecture/security-architecture.md) · [Threat model](docs/security/threat-model.md) · [Residual risks](docs/security/residual-risks.md)
* [State machine](docs/security/state-machine.md) · [Key lifecycle](docs/security/key-lifecycle.md)
* Protocols: [SV-LOCAL-1](docs/protocol/SV-LOCAL-1.md) · [SV-BACKUP-1](docs/protocol/SV-BACKUP-1.md)
* [Architecture decision records](docs/adr/README.md) (19)
* [Feature specifications](docs/features/README.md) (28)
* [Test plan and traceability](docs/testing/test-plan.md) · [Mac hardware acceptance](docs/testing/mac-poc-acceptance.md) · [Release checklist](docs/guides/release-checklist.md)

## Third-party material

* Argon2 reference implementation, © Daniel Dinu, Dmitry Khovratovich, Jean-Philippe Aumasson,
  Samuel Neves — CC0 1.0 / Apache 2.0 (`Sources/CArgon2/LICENSE`).
* EFF Large Wordlist for Passphrases — Electronic Frontier Foundation, CC BY 3.0 US.

## License

MIT (see `LICENSE`), except the third-party material above.
