# Secret Vault

A personal, offline secrets vault for macOS, iPhone and iPad: passwords, API keys, 2FA recovery
codes, SSH private keys, secure notes and authenticator (TOTP) seeds, encrypted on your device and
opened only with Touch ID or Face ID.

> **Status (0.4.0, pre-release):** builds and installs on macOS 27.2; all automated tests and the 100k
> fuzz gate pass; the iPhone/iPad app builds and its layouts are checked in the Simulator; a real Touch ID
> enrollment change was handled on hardware (see the
> [evidence](docs/testing/evidence/2026-12-15-fingerprint-change/README.md)). Remaining hardware
> self-tests and the iPhone/iPad device test are tracked in the
> [release checklist](docs/guides/release-checklist.md).
> Don't make it the only copy of critical secrets until the
> [release checklist](docs/guides/release-checklist.md) is complete.

## What it does

* **Strict Touch ID / Face ID.** The vault key is a device-only Keychain item that only biometrics
  can release. Your device password can't open the vault. The Touch ID request appears inside the
  window, and the lock screen asks by itself.
* **Every sensitive action asks again.** Editing, deleting, export, settings, security diagnostics,
  developer tools and key rotation always need a fresh fingerprint (ADR-020). Reveal and copy may
  reuse one for a short, configurable time.
* **Fingerprint changes need your recovery phrase.** If fingerprints or Face ID change, the vault
  warns you and only your six-word recovery phrase re-links it to the new enrollment, under a new
  key (ADR-021). Someone who knows your device password and adds their own finger gets nothing.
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
  default on the Mac and auto-clears. The vault locks on app switch, sleep and idle, and its window
  is hidden from screen capture (the iPhone/iPad app covers itself in the app switcher).
* **Nothing collected.** No account, analytics or tracking; the developer receives nothing. See the
  [privacy policy](PRIVACY.md) and *Settings → About & Legal* in the app.
* **Any screen size.** On the Mac the layout follows the window: one, two or three columns. iPhone
  and iPad use a list with details beside or after it. Sheets never outgrow their window, and long
  values scroll instead of being cut or hyphenated. Checked down to accessibility text sizes.

## Repository layout

| Path | Contents |
|---|---|
| `Sources/SecretVaultCore` | Cryptography, formats (SV-LOCAL-1, SV-BACKUP-1), storage, import/merge, TOTP, recovery phrase, state machine, engine |
| `Sources/SecretVaultApple` | Biometric Keychain key store (with in-window presentation and enrollment marker), clipboard, file protection, MAC-P self-test harness |
| `Sources/CArgon2` | Vendored Argon2 reference implementation (PHC, CC0/Apache-2.0) |
| `App/` | SwiftUI apps (XcodeGen `project.yml`): `Shared/`, `macOS/` (target `SecretVault`), `iOS/` (target `SecretVaultiOS`, iPhone + iPad) |
| `Tests/` | Unit, known-answer, tamper, fuzz, crash-consistency and interop tests |
| `tools/reference` | Independent Python implementation of both file formats + fixture generator |
| `docs/` | Architecture, 24 ADRs, protocols, threat model, test plan and evidence, 30 feature specs, guides |
| `legacy/electron-backup-codes` | The earlier Electron prototype (unencrypted; superseded) |

## Quick start

```bash
swift test                                    # automated tests
brew install xcodegen
cd App && SV_TEAM_ID=<your Team ID> xcodegen generate && open SecretVault.xcodeproj
```

Install a verified Release build into /Applications: `zsh scripts/install-release.sh <Team ID>`.

Releases are source only for now (see [publishing](docs/guides/publishing.md)): download a release or clone,
then build with your own Apple ID as above.

Full instructions: [docs/guides/building.md](docs/guides/building.md). Using it:
[user guide](docs/guides/user-guide.md). If something goes wrong: [recovery runbook](docs/guides/recovery-runbook.md).

## Documentation

* [Security architecture](docs/architecture/security-architecture.md) · [Threat model](docs/security/threat-model.md) · [Residual risks](docs/security/residual-risks.md)
* [State machine](docs/security/state-machine.md) · [Key lifecycle](docs/security/key-lifecycle.md)
* Protocols: [SV-LOCAL-1](docs/protocol/SV-LOCAL-1.md) · [SV-BACKUP-1](docs/protocol/SV-BACKUP-1.md)
* [Architecture decision records](docs/adr/README.md) (24)
* [Feature specifications](docs/features/README.md) (30)
* [Test plan and traceability](docs/testing/test-plan.md) · [Mac hardware acceptance](docs/testing/mac-poc-acceptance.md) · [Release checklist](docs/guides/release-checklist.md)

* [Changelog](CHANGELOG.md) · [Privacy policy](PRIVACY.md) · [Security policy](SECURITY.md) · [Contributing](CONTRIBUTING.md) ·
  [Publishing a release](docs/guides/publishing.md)

## Contributing and support

Bug reports, testing on your devices, security review and docs fixes are all welcome. See
[CONTRIBUTING.md](CONTRIBUTING.md). Security problems go to a private report ([SECURITY.md](SECURITY.md)).

## Third-party material

* Argon2 reference implementation, © Daniel Dinu, Dmitry Khovratovich, Jean-Philippe Aumasson,
  Samuel Neves — CC0 1.0 / Apache 2.0 (`Sources/CArgon2/LICENSE`).
* EFF Large Wordlist for Passphrases — Electronic Frontier Foundation, CC BY 3.0 US.

Both are credited in the app under *Settings → About & Legal*.

## License

MIT (see `LICENSE`), except the third-party material above. Provided "as is", without warranty: keep your
recovery phrase and backups safe.
