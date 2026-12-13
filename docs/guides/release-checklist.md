# Release checklist (personal deployment)

A build may hold real secrets only when every box is ticked and evidence is committed under
`docs/testing/evidence/<date>-<commit>/`. Until then: synthetic data only, or run alongside your
existing backup (ADR decision from planning round 3).

## Automated

- [x] `swift test` passes on the M4 MacBook Air (74 tests, 2026-12-12)
- [x] Fuzz gate (2026-12-12, 100k + 100k, see evidence): `SV_FUZZ_ITERATIONS=100000 swift test --filter testMutatedBackupsNeverCrashOrSucceed`
- [ ] Interop fixtures regenerated with `tools/reference/make_fixtures.py` still pass
- [x] Argon2id profile 1 benchmark recorded (median 68.4 ms on the M4)

- [x] Release build passes `scripts/install-release.sh --verify-only` (no get-task-allow, no network entitlements)

## Hardware (Milestone 1)

- [ ] MAC-P01 … MAC-P06, P08 … P12 pass (`poc-evidence.json`)
- [ ] MAC-P07 performed with consent after a verified backup, then vault restored
- [ ] Unlock, reveal, copy, export, import, restore each prompt Touch ID as specified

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
- [ ] `docs/features/*` status lines updated with evidence links
