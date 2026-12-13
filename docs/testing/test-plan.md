# Test plan and traceability

Passing tests is evidence, not proof of security. Every release-blocking ID below must pass; a high
overall pass rate does not compensate for a single failure.

## How to run

```bash
swift test                                   # all automated tests (SecretVaultCoreTests, SecretVaultAppleTests)
SV_FUZZ_ITERATIONS=100000 swift test --filter testMutatedBackupsNeverCrashOrSucceed   # full fuzz gate
python3 tools/reference/make_fixtures.py /tmp/fx   # regenerate interop fixtures (needs argon2-cffi cbor2 cryptography)
```

Hardware tests (Touch ID/Keychain) run inside the app: Settings ▸ Security diagnostics. See
[mac-poc-acceptance.md](mac-poc-acceptance.md). Record results in `docs/testing/evidence/`.

## Cryptography and persistence

| ID | Requirement | Automated test(s) | Status |
|---|---|---|---|
| CRYPTO-01 | AES-GCM known-answer vectors match | `CryptoTests.testAESGCMKnownAnswer` (NIST TC16 + Python cross-check) | written |
| CRYPTO-02 | Argon2id and HKDF vectors match | `testArgon2idRFC9106Vector`, `testArgon2idProductionProfileMatchesReference`, `testHKDFKnownAnswer` | written |
| CRYPTO-03 | Any single-bit change rejected | `testAEADRejectsEverySingleBitFlip`, `LocalVaultTests.testEveryByteTamperIsDetected`, `BackupFormatTests.testWrongPhraseAndTampering` | written |
| CRYPTO-04 | Fresh nonces | `testFreshNoncePerEncryption` | written |
| CRYPTO-05 | Missing/substituted records detected | `testRecordSubstitutionAndRemovalDetected` | written |
| CRYPTO-06 | No plaintext markers on disk | `testNoPlaintextOnDisk` (UTF-8 and UTF-16 scan of every file in the vault folder) | written |

## Authentication and lifecycle

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| AUTH-01 | Cancel/failure never grants access | `VaultEngineTests.testCancelAndFailureFailClosed`, MAC-P04, MAC-P05 | written / hardware |
| AUTH-02 | Enrollment change invalidates binding; recovery works | `testBindingInvalidationLeadsToRecovery`, MAC-P07 | written / hardware |
| AUTH-03 | No password fallback | `testOnlyOneRouteToUnlocked`, MAC-P06 | written / hardware |
| AUTH-04 | Background, system lock, idle → locked | `testLockTriggers`; manual app check (release checklist) | written / manual |
| AUTH-05 | Reveal/copy re-authorise via Keychain | `testReauthorizationUsesKeyStore`, `testReauthPolicy` | written |

## Backup, recovery and import

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| BACKUP-01 | Restores without original Keychain material | `testBindingInvalidationLeadsToRecovery`, `FixtureInteropTests` (Python-made backups); second-Mac drill | written / manual |
| BACKUP-02 | Wrong phrase / modified file → no plaintext, no change | `testWrongPhraseAndTampering` | written |
| BACKUP-03 | Unsupported versions, unknown profiles, bad lengths fail before KDF | `testPreflightRejectsBeforeKeyDerivation`, `testTestProfileRejectedByDefault` | written |
| BACKUP-04 | Interrupted commit leaves old or new vault | `testCrashConsistencyAtEveryWriteStep`, `testCreateFailureRemovesKey` | written |
| BACKUP-05 | Conflicts never overwrite without a decision | `testPlanStatusesAndResolutions`, `testImportMergeIsAtomicAndVerified` | written |
| BACKUP-06 | Freshness tracked accurately | `testBackupFreshness` | written |

## Platform and data handling

| ID | Requirement | Test(s) | Status |
|---|---|---|---|
| PLATFORM-01 | No network connections | Sandbox entitlements (no network keys); verify with `codesign -d --entitlements -` and Little Snitch/`nettop` during a full scenario | manual |
| PLATFORM-02 | Backup exclusion and permissions | `PlatformTests.testBackupExclusion`, `testFilePermissionsAreOwnerOnly`, Diagnostics sheet | written |
| PLATFORM-03 | Clipboard opt-in and ownership | `testClipboardClearsOnlyOwnContent`, `testClipboardAutoClear` | written |
| PLATFORM-04 | No secrets in app switcher/screens | `sharingType = .none`; lock on deactivate; manual check with Screenshot.app | manual |
| PLATFORM-05 | Byte-exact round trip | `testByteExactRoundTrip`, `testPreservesUnusualText`, fixture checks | written |

## Additional evidence

| Area | Test |
|---|---|
| Parser robustness | `CBORTests.testRejectsNonCanonicalAndUnsupportedEncodings`, `testDepthLimit`, `testMutationFuzzNeverCrashes` (20 000 mutations), `testMutatedBackupsNeverCrashOrSucceed` (3 000 by default; 100 000 for the release gate) |
| TOTP | `TOTPTests.testRFC6238Vectors` (all 18 RFC 6238 vectors), boundaries, Base32, otpauth URIs |
| Interoperability | `FixtureInteropTests` — files produced by `tools/reference/sv_reference.py` (argon2-cffi, cbor2, cryptography) |
| State machine | exhaustive state × event check |
| Key rotation | `testKeyRotation`, `testKeyRotationReencryptsEverything` |

"written" means the test exists in the repository. Pass/fail results for a given build are recorded
in `docs/testing/evidence/` together with the commit hash.
