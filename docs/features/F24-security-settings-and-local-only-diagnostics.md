# F24: Security settings and local-only diagnostics

**Status:** Implemented · 82 automated tests pass (2026-12-15, [evidence](../testing/evidence/2026-12-15-v0.3.4/README.md)) · hardware checks: [Mac acceptance](../testing/mac-poc-acceptance.md)

## Purpose

Lets the user tune policy within safe bounds and see the security state without exposing secrets.

## Behaviour and workflow

- Idle timeout, reveal grace, clipboard opt-in (Mac) and clear time; key rotation; delete vault (type DELETE).
- **If Touch ID / Face ID changes** shows whether the recovery phrase can re-link the vault, with **Turn On…** for vaults made before F29.
- Saving settings requires Touch ID / Face ID.
- **Security Diagnostics** asks for Touch ID / Face ID every time it opens (no grace window). It shows the version, signing team, biometrics, vault location, file protection, backup exclusion, key presence, revision and the recent encrypted history with readable names.
- **Developer Tools** (Mac only) is a separate window behind its own Touch ID check, every time. It hosts the MAC-P01…P12 self-tests, which use a separate synthetic key: Start over, guided password check (P06), results saved to `poc-evidence.json` and the unified log.

## Platforms

macOS, iOS, iPadOS. Developer Tools: macOS only.

## Data and validation

Ranges enforced in `VaultSettings.validate`.

## Interfaces and trust boundary

`SettingsSheet`, `DiagnosticsSheet`, `DeveloperToolsSheet`, `SecurityProofOfConcept`; `SensitiveOperation.viewDiagnostics` and `.developerTools` always require a fresh check.

## Security: threats and controls

Diagnostics and self-test results never show secret values or key bytes. Opening either window needs a fresh biometric check (T19, ADR-020). (IDs refer to the [threat model](../security/threat-model.md).)

## Errors, cancellation and recovery

—

## Acceptance tests

- `testBackupFreshness` (settings path)
- MAC-P01…P12
- `testDiagnosticsAlwaysNeedAFreshBiometricCheck`

## Accessibility and performance

—

## Known limitations

Diagnostics are local only; nothing is sent anywhere.

## Code

`App/Shared/SettingsViews.swift`, `App/macOS/DeveloperTools.swift`

## Change history

- 2026-12-12 — first implementation (branch `feature/secret-vault`).
- 2026-12-15 — Diagnostics behind Touch ID; self-tests moved to Developer Tools (own Touch ID check, Start over, fixes to P02/P07/P09/P10); fingerprint-change setting.
- 2026-12-15 — Settings gains an About section linking to About & Legal (F30, 0.4.0).
