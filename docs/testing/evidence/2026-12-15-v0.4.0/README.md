# Evidence: 2026-12-15, version 0.4.0

Machine: MacBook Air 13-inch M4 (2025), macOS 27.2.1, Xcode 27.2, Swift 6.4.2.
Personal paths and the signing certificate's Apple ID are masked in the logs.

What changed since [0.3.4](../2026-12-15-v0.3.4/README.md): the About & Legal page (F30, ADR-024),
`PRIVACY.md`, `SECURITY.md`, `CHANGELOG.md`, and the macOS copyright line. No change to the security
core, the file formats or the entitlements.

## Automated

| Check | Result |
|---|---|
| `swift test` | **82 tests passed, 0 failed** (77 SecretVaultCoreTests, 5 SecretVaultAppleTests): `swift-test.log` |
| iPhone/iPad app | `xcodebuild -scheme SecretVaultiOS` for the iOS Simulator: **BUILD SUCCEEDED** |
| Release build | `scripts/install-release.sh --verify-only`: valid signature, team 3HH99GXYHY, hardened runtime, sandbox, Keychain group, **no get-task-allow, no network entitlements** (unchanged from 0.3.4; the page's links open in the system browser): `release-verify.log` |

The logs were recorded on the commit that added the policies and evidence notes. The one later commit
changes only the page's one-line description and adds a DEBUG-only demo screen.

## Layout review (synthetic demo data only)

| Where | Screens | Result |
|---|---|---|
| iPhone SE (3rd gen), standard and accessibility XL text | `about` (top), `about-end` (licence, credits, links), `settings`, `onboarding` | No overlap or truncation; long titles and the credits wrap; *Privacy, licence and credits* fits below the welcome buttons |
| iPhone 17 Pro Max, iPad mini, iPad Pro 13-inch | `about`, `about-end`, `settings`, `onboarding` | No overlap; on iPad the page opens as a centred sheet |
| Mac | `about` at 380 × 700 and 720 × 760, `settings` and `onboarding` at 380 × 700 | Built and launched. The visual check is still to do: the screenshot tool attached to the installed copy that was open at the time. The page is the same SwiftUI `Form` as Settings, and Settings already passes at these sizes |

## Policy checks

| Check | Result |
|---|---|
| Every privacy statement on the page and in `PRIVACY.md` matches the code | No network entitlement (ADR-017); vault file excluded from OS backups (ADR-013); biometrics via Keychain ACL only (ADR-015); generic prompt reasons and code-only logs (ADR-023 §3); wrong-phrase counter file holds no secrets (ADR-021) |
| Third-party licences | EFF wordlist CC BY 3.0 US: attribution now shown in the app. Argon2: CC0 1.0 option, credited |
| Copyright line | macOS `NSHumanReadableCopyright` now names the MIT licence; it previously said "Personal use" |
| Privacy scan of the tracked files | No secrets, personal paths or e-mail addresses beyond the author's name in `LICENSE`, the Team ID and the bundle identifier, all public by design |
