# Changelog

Notable changes to Secret Vault. Versions follow [semantic versioning](https://semver.org); while the
version starts with 0, any release may change behaviour. Each release has dated test evidence in
[docs/testing/evidence](docs/testing/evidence/README.md).

## [0.4.2] - 2026-12-15

### Added
- Contribution guide (`CONTRIBUTING.md`), issue forms for bugs and feature requests, and a pull-request
  checklist.

### Fixed
- `scripts/install-release.sh` failed in a fresh clone or an unpacked release download ("no such file or
  directory: .build/release-build.log"), because the build folder didn't exist yet.

## [0.4.1] - 2026-12-15

### Changed
- The GitHub repository was renamed from `ADX_CoDo` to `secret_vault`. The links on the About & Legal page,
  in the policies and in the docs now use the new address (old links keep redirecting).
- Python bytecode cache removed from the repository and ignored.

## [0.4.0] - 2026-12-15

First public release (source only, marked pre-release).

### Added
- **About & Legal** page (Settings → About & Legal, and *Privacy, licence and credits* on the welcome
  screen). It shows the version, a plain-language privacy summary, the no-warranty notice, the full MIT
  licence text, and credits for the Argon2 reference implementation and the EFF wordlist (F30, ADR-024).
- [`PRIVACY.md`](PRIVACY.md) privacy policy, [`SECURITY.md`](SECURITY.md) vulnerability-reporting policy and
  this changelog.

### Changed
- The macOS copyright line now names the MIT licence. It previously said "Personal use", which contradicted
  the licence.

## [0.3.4] - 2026-12-15

Covers the 0.3.0 to 0.3.4 development builds.

### Added
- **Fingerprint-change protection.** After a Touch ID / Face ID enrollment change the vault locks, warns,
  and re-links only with the recovery phrase, under a new key (F29, ADR-021).
- **Every edit and every delete needs a fresh biometric check** (ADR-020), as do Security Diagnostics and
  Developer Tools.
- Developer Tools window (macOS) with the Touch ID / Keychain self-tests on a separate synthetic key.

### Changed
- Layout follows the window or screen size on Mac, iPhone and iPad, with nothing overlapping (ADR-022).
- On the Mac the Touch ID request appears inside the window and starts by itself; the window opens filling
  the screen (ADR-023).
- Biometric prompt texts no longer contain item names.

## [0.2.0] - 2026-12-12

### Added
- Shared SwiftUI app for macOS and iPhone/iPad, with file pickers and a synthetic-data demo mode for
  screenshots.

## [0.1.0] - 2026-12-12

### Added
- Swift security core: SV-LOCAL-1 vault and SV-BACKUP-1 backup formats, Argon2id recovery phrase, strict
  CBOR, encrypted Trash, transactional import, TOTP, authentication state machine; macOS app; tests and an
  independent Python reference implementation.
- App icon, and a Release install script that verifies the sandbox, hardened runtime and entitlements.

[0.4.2]: https://github.com/aftabrakinsad/secret_vault/releases/tag/v0.4.2
[0.4.1]: https://github.com/aftabrakinsad/secret_vault/releases/tag/v0.4.1
[0.4.0]: https://github.com/aftabrakinsad/secret_vault/releases/tag/v0.4.0
[0.3.4]: https://github.com/aftabrakinsad/secret_vault/commit/634c026
[0.2.0]: https://github.com/aftabrakinsad/secret_vault/commit/390634e
[0.1.0]: https://github.com/aftabrakinsad/secret_vault/commit/09bc506
