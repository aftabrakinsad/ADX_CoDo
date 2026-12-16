# Release checklist (personal deployment)

A build may hold real secrets only when every box is ticked and evidence is committed under
`docs/testing/evidence/<date>-<commit>/`. Until then: synthetic data only, or run alongside your
existing backup (ADR decision from planning round 3).

## Automated

- [x] `swift test` passes on the M4 MacBook Air (82 tests, 2026-12-15, version 0.4.0)
- [x] Fuzz gate (2026-12-12, 100k + 100k, see evidence): `SV_FUZZ_ITERATIONS=100000 swift test --filter testMutatedBackupsNeverCrashOrSucceed`
- [ ] Interop fixtures regenerated with `tools/reference/make_fixtures.py` still pass
- [x] Argon2id profile 1 benchmark recorded (median 68.4 ms on the M4)

- [x] Release build passes `scripts/install-release.sh --verify-only` (no get-task-allow, no network entitlements; 0.4.0, 2026-12-15)
- [x] iPhone/iPad app builds for the Simulator (2026-12-15)
- [x] Layout review with synthetic data: Mac at 380, 720 and 1100 pt; iPhone SE (incl. accessibility XL), iPhone Pro Max, iPad mini, iPad Pro 13-inch

## Hardware (Mac self-tests: Settings ▸ Developer tools…)

- [x] MAC-P01, P04, P05, P06, P08 pass (2026-12-15; P06 owner-reported)
- [x] MAC-P07: real fingerprint change handled by the re-link flow (2026-12-15, evidence)
- [ ] MAC-P02, P03, P09, P10, P11, P12 re-run after the self-test fixes in 0.3.3–0.3.4 (P09 after a restart)
- [ ] Unlock, reveal, copy, edit, Move to Trash, export, import, restore, Diagnostics and Developer Tools each prompt as specified
- [ ] iPhone or iPad: install on a device; Face ID unlock, re-link after a Face ID change, export and restore

## Manual platform checks

- [ ] PLATFORM-01: during a full scenario, no network activity from Secret Vault (`nettop -p "Secret Vault"`, or a firewall monitor); `codesign -d --entitlements - "Secret Vault.app"` shows no network entitlements
- [ ] PLATFORM-02: Diagnostics shows permissions 600 and *Excluded from backup: yes*
- [ ] PLATFORM-04: screenshot (⇧⌘5) and screen sharing show a blank window; app switcher snapshot shows the lock screen
- [ ] AUTH-04: lock on ⌘-Tab away, ⌘H, minimise, ⌃⌘Q, lid close, idle timeout
- [ ] Clipboard: off by default; when on, clears after N s; doesn't clear something copied later
- [ ] Recovery drill and second-Mac restore (BACKUP-01) done with the newest backup
- [ ] VoiceOver can reach every control; keyboard-only use works

## Review

- [ ] Manual code review of `Sources/SecretVaultCore` and `Sources/SecretVaultApple` (crypto, parsing, key handling) by someone other than the author
- [ ] Threat model and residual risks re-read and accepted
- [x] `docs/features/*` status lines updated with evidence links (2026-12-15)

## Publishing (each GitHub release)

- [ ] About & Legal and `PRIVACY.md` still accurate (network, storage, logging, clipboard unchanged, ADR-024)
- [ ] Version and build bumped in `App/project.yml`; `CHANGELOG.md` entry dated
- [ ] Evidence folder for the release commit committed; links checked
- [ ] Release created from a tag on `master`, marked pre-release until every box above is ticked ([publishing guide](publishing.md))
