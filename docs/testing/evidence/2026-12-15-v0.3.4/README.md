# Evidence: 2026-12-15, version 0.3.4 (commit f8449b7)

Machine: MacBook Air 13-inch M4 (2025), macOS 27.2.1, Xcode 27.2, Swift 6.4.2.
Personal paths and the signing certificate's Apple ID are masked in the logs.

## Automated

| Check | Result |
|---|---|
| `swift test` | **82 tests passed, 0 failed** (77 SecretVaultCoreTests, 5 SecretVaultAppleTests) — `swift-test.log` |
| New since 2026-12-12 | Re-link after a fingerprint change, wrong-phrase slow-down, re-link surviving two key rotations, turning re-link on for an older vault, tampered re-link section (ADR-021); edit and delete always re-authorise, edit grants are single-use, per-item and expire, Security Diagnostics and Developer Tools always re-authorise (ADR-020) |
| iPhone/iPad app | `xcodebuild -scheme SecretVaultiOS` for the iOS Simulator: **BUILD SUCCEEDED** |
| Release build | `scripts/install-release.sh --verify-only`: valid signature, team 3HH99GXYHY, hardened runtime, sandbox, Keychain group, **no get-task-allow, no network entitlements** — `release-verify.log` |

## Layout review (synthetic demo data only)

The DEBUG-only demo mode (`-SVDemo <screen>`) renders each screen with made-up data; the real
vault window can't be captured (`sharingType = .none`).

| Where | Checked | Result |
|---|---|---|
| iPhone SE (3rd gen), incl. accessibility XL text | all 22 screens | No overlaps; fixed: floating search bar over rows, truncated titles, hyphenated values, icon/title overlap and truncated buttons at XL text |
| iPhone 17 Pro Max | all 22 screens | No overlaps |
| iPad mini, iPad Pro 13-inch | all 22 screens | No overlaps; fixed: a third column overlaid the detail (now list + detail with a Vault menu) |
| Mac window 380 × 440 (minimum) | list, detail, settings, editor, import, lock screen with Touch ID, fingerprint-change screen, Turn On sheet | One column with Back; sheets fit inside the window; fixed: three squeezed columns, sheets wider than the window, cramped phrase field |
| Mac window 720 × 520 | list + detail, Touch ID card | Two columns with Vault menu; fixed: truncated backup banner |
| Mac window 1100 × 700 | three columns | No overlaps |

## Hardware (owner at the sensor)

| Test | Result |
|---|---|
| Real fingerprint added with the vault in use | **Pass**: see [2026-12-15-fingerprint-change](../2026-12-15-fingerprint-change/README.md) |
| MAC-P01 Preflight | **Pass**: Touch ID enrolled; team 3HH99GXYHY; Data Protection Keychain OK |
| MAC-P04 Cancellation | **Pass**: errSecUserCanceled, no key material |
| MAC-P05 Wrong finger | **Pass**: an unenrolled finger was denied. An earlier attempt with an enrolled finger released the key, as it should |
| MAC-P06 Password fallback | **Pass (owner-reported)**: no password option; the Mac password cannot release the key. Earlier "yes" entries in the log were the checkboxes being tried out, before the guided "Show prompt" step was added in 0.3.4 |
| MAC-P07 Enrollment change | **Pass** via the real vault (above) |
| MAC-P08 No reuse | **Pass**: two consecutive reads each needed Touch ID |
| MAC-P02, P03, P09–P12 | **To re-run.** Defects in the self-test kit (fixed in 0.3.3 and 0.3.4) made these results unreliable: a repeated P02 recorded a failure, "Start over" didn't delete the test key, and P10 treated a sandboxed "not allowed" as a failure |

Results come from the app's unified log (`com.rakinsadaftab.secretvault`, category `auth`, `poc:`
lines). They record step names, outcomes and OSStatus / LAError codes only.
