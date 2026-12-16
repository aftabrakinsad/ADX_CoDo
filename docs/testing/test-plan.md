# Test plan and traceability

Passing tests is evidence, not proof of security. Every release-blocking ID below must pass; a high
overall pass rate does not compensate for a single failure.

## How to run

```bash
swift test                                   # all automated tests (SecretVaultCoreTests, SecretVaultAppleTests)
SV_FUZZ_ITERATIONS=100000 swift test --filter testMutatedBackupsNeverCrashOrSucceed   # full fuzz gate
python3 tools/reference/make_fixtures.py /tmp/fx   # regenerate interop fixtures (needs argon2-cffi cbor2 cryptography)
```

Hardware tests (Touch ID/Keychain) run inside the app: **Settings ▸ Developer tools…** (Mac). See
[mac-poc-acceptance.md](mac-poc-acceptance.md). Layouts are reviewed with synthetic data through the
DEBUG-only demo mode (ADR-022). Record results in `docs/testing/evidence/`.

## Cryptography and persistence

| ID | Requirement | Automated test(s) | Status |
|---|---|---|---|
| CRYPTO-01 | AES-GCM known-answer vectors match | `CryptoTests.testAESGCMKnownAnswer` (NIST TC16 + Python cross-check) | pass (2026-12-12) |
| CRYPTO-02 | Argon2id and HKDF vectors match | `testArgon2idRFC9106Vector`, `testArgon2idProductionProfileMatchesReference`, `testHKDFKnownAnswer` | pass (2026-12-12) |
| CRYPTO-03 | Any single-bit change rejected | `testAEADRejectsEverySingleBitFlip`, `LocalVaultTests.testEveryByteTamperIsDetected`, `BackupFormatTests.testWrongPhraseAndTampering` | pass (2026-12-12) |
| CRYPTO-04 | Fresh nonces | `testFreshNoncePerEncryption` | pass (2026-12-12) |
| CRYPTO-05 | Missing/substituted records detected | `testRecordSubstitutionAndRemovalDetected` | pass (2026-12-12) |
| CRYPTO-06 | No plaintext markers on disk | `testNoPlaintextOnDisk` (UTF-8 and UTF-16 scan of every file in the vault folder) | pass (2026-12-12) |
| CRYPTO-07 | Re-link section authenticated and bound to the vault key; survives key rotation | `testTamperedRelinkSectionIsAnIntegrityError`, `testKeyRotationKeepsTheRelinkWorking` | pass (2026-12-15) |

## Authentication and lifecycle

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| AUTH-01 | Cancel/failure never grants access | `VaultEngineTests.testCancelAndFailureFailClosed`, MAC-P04, MAC-P05 | pass (automated and hardware, 2026-12-15) |
| AUTH-02 | Enrollment change invalidates binding; recovery works | `testBindingInvalidationLeadsToRecovery`, MAC-P07 | pass (automated; hardware via the real vault, 2026-12-15) |
| AUTH-03 | No password fallback | `testOnlyOneRouteToUnlocked`, MAC-P06 | pass (automated; hardware owner-reported, 2026-12-15) |
| AUTH-04 | Background, system lock, idle → locked | `testLockTriggers`; manual app check (release checklist) | pass / manual pending |
| AUTH-05 | Reveal/copy re-authorise via Keychain | `testReauthorizationUsesKeyStore`, `testReauthPolicy` | pass (2026-12-12) |
| AUTH-06 | Every edit and Trash move needs a fresh check; edit grants are single-use, per item, expiring, dropped on lock (ADR-020) | `testEveryEditNeedsAFreshBiometricCheck`, `testDeletingAlwaysNeedsAFreshBiometricCheck` | pass (2026-12-15) |
| AUTH-07 | Security Diagnostics and Developer Tools always re-authorise | `testDiagnosticsAlwaysNeedAFreshBiometricCheck` | pass (2026-12-15) |
| AUTH-08 | Enrollment change re-links only with the recovery phrase, under a new key, nothing lost (ADR-021) | `testNewVaultsCanBeRelinkedWithThePhraseAfterAFingerprintChange`, `testOlderVaultsTurnTheRelinkOnWithTheirOwnPhrase`; real fingerprint change on hardware | pass (2026-12-15) |
| AUTH-09 | Wrong phrases are slowed down (3 free, then 30 s doubling to 1 h) | `testWrongPhrasesAreSlowedDown` | pass (2026-12-15) |

## Backup, recovery and import

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| BACKUP-01 | Restores without original Keychain material | `testBindingInvalidationLeadsToRecovery`, `FixtureInteropTests` (Python-made backups); second-Mac drill | pass / manual pending |
| BACKUP-02 | Wrong phrase / modified file → no plaintext, no change | `testWrongPhraseAndTampering` | pass (2026-12-12) |
| BACKUP-03 | Unsupported versions, unknown profiles, bad lengths fail before KDF | `testPreflightRejectsBeforeKeyDerivation`, `testTestProfileRejectedByDefault` | pass (2026-12-12) |
| BACKUP-04 | Interrupted commit leaves old or new vault | `testCrashConsistencyAtEveryWriteStep`, `testCreateFailureRemovesKey` | pass (2026-12-12) |
| BACKUP-05 | Conflicts never overwrite without a decision | `testPlanStatusesAndResolutions`, `testImportMergeIsAtomicAndVerified` | pass (2026-12-12) |
| BACKUP-06 | Freshness tracked accurately | `testBackupFreshness` | pass (2026-12-12) |

## Platform and data handling

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| PLATFORM-01 | No network connections | Sandbox entitlements (no network keys); verify with `codesign -d --entitlements -` and Little Snitch/`nettop` during a full scenario | manual |
| PLATFORM-02 | Backup exclusion and permissions | `PlatformTests.testBackupExclusion`, `testFilePermissionsAreOwnerOnly`, Diagnostics sheet | pass (2026-12-12) |
| PLATFORM-03 | Clipboard opt-in and ownership | `testClipboardClearsOnlyOwnContent`, `testClipboardAutoClear` | pass (2026-12-12) |
| PLATFORM-04 | No secrets in app switcher/screens | `sharingType = .none`; lock on deactivate; manual check with Screenshot.app | manual |
| PLATFORM-05 | Byte-exact round trip | `testByteExactRoundTrip`, `testPreservesUnusualText`, fixture checks | pass (2026-12-12) |
| PLATFORM-06 | No overlap or truncation at any supported size | Screenshot review with synthetic data: Mac 380/720/1100 pt, iPhone SE (incl. accessibility XL), iPhone Pro Max, iPad mini, iPad Pro 13-inch | pass (2026-12-15) |
| PLATFORM-07 | No vault content in system logs | Generic biometric reasons (ADR-023); log review during the hardware session | pass (2026-12-15) |
| PLATFORM-08 | Legal and privacy notices shown in the app, readable before a vault exists, without network access | Demo screens `about` (380 and 720 pt), `settings` and `onboarding` at 380 pt; iOS build; entitlement check (F30, ADR-024) | pass on iPhone/iPad; Mac visual check pending (2026-12-15) |

## Additional evidence

| Area | Test |
|---|---|
| Parser robustness | `CBORTests.testRejectsNonCanonicalAndUnsupportedEncodings`, `testDepthLimit`, `testMutationFuzzNeverCrashes` (20 000 mutations), `testMutatedBackupsNeverCrashOrSucceed` (3 000 by default; 100 000 for the release gate — passed 2026-12-12) |
| TOTP | `TOTPTests.testRFC6238Vectors` (all 18 RFC 6238 vectors), boundaries, Base32, otpauth URIs |
| Interoperability | `FixtureInteropTests` — files produced by `tools/reference/sv_reference.py` (argon2-cffi, cbor2, cryptography) |
| State machine | exhaustive state × event check |
| Key rotation | `testKeyRotation`, `testKeyRotationReencryptsEverything` |

"written" means the test exists in the repository. Pass/fail results for a given build are recorded
in `docs/testing/evidence/` together with the commit hash.
