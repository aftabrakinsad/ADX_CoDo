# Evidence — 2026-12-12, commit 1237666

Machine: MacBook Air 13-inch M4 (2025), macOS 27.2.1, Xcode 27.2, Swift 6.4.2.

| Check | Result |
|---|---|
| `swift test` | **73 tests passed, 0 failed** (68 SecretVaultCoreTests, 5 SecretVaultAppleTests) — `swift-test.log` |
| Known-answer vectors | AES-GCM (NIST TC16), HKDF (RFC 5869), Argon2id (RFC 9106 + production profile vs argon2-cffi), TOTP (RFC 6238, 18 vectors): pass |
| Interop | Backups and a local vault written by `tools/reference/sv_reference.py` open and match byte-for-byte |
| Fuzz | 20 000 CBOR mutations; 3 000 backup mutations (default). 100 000-input gate not yet run |
| App build | `xcodebuild` compile-only build (CODE_SIGNING_ALLOWED=NO): **succeeded**, no warnings in project sources — `app-build.log` |
| Signed build (commit 77ef848) | **Succeeded** with Personal Team `3HH99GXYHY` (free account). `codesign --verify --strict` valid; hardened runtime; entitlements: app-sandbox, files.user-selected.read-write, keychain-access-groups `3HH99GXYHY.com.rakinsadaftab.secretvault`; **no network entitlements** (Debug build also has get-task-allow) |
| MAC-P01…P12 | Not run yet — needs the owner at the Touch ID sensor |

Bugs found and fixed during this run: escaping closure in `LocalVault.commit` (compile), CryptoKit
`Data` slices indexed from 0 in `AEAD.seal` callers (test crash), generic inference in `AppModel`
(compile), phrase verifier broken by key rotation (caught earlier by `testKeyRotationReencryptsEverything`).
