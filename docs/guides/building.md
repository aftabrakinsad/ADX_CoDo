# Building and running

## Requirements

* Apple silicon Mac with Touch ID, macOS 14 or later (developed for macOS Golden Gate 27.2).
  The iPhone/iPad app needs iOS/iPadOS 17 or later.
* Xcode with the macOS SDK for your OS version (Xcode ▸ Settings ▸ Accounts signed in with your Apple ID).
* [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
* Your Apple **Team ID** (10 characters). Xcode ▸ Settings ▸ Accounts ▸ select the team, or:
  ```bash
  security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject   # OU=<Team ID>
  ```

The Data Protection Keychain only works for builds signed by a team with the
`keychain-access-groups` entitlement. An ad-hoc ("Sign to Run Locally") build will fail with
`errSecMissingEntitlement (-34018)`, and onboarding will tell you so. A free Personal Team works:
verified 2026-12-12 on macOS 27.2.1 / Xcode 27.2 (Xcode creates the certificate and profile on the
first build with `-allowProvisioningUpdates`).

## 1. Run the automated tests

```bash
git clone https://github.com/aftabrakinsad/secret_vault.git
cd secret_vault
swift test
```

This builds the vendored Argon2 C code, the core and Apple libraries, and runs every unit,
known-answer, interop and fuzz test. Keychain/Touch ID behaviour is not covered here (no signed
host app); it is tested in the app (step 3).

## 2. Build the app

```bash
cd App
SV_TEAM_ID=ABCDE12345 xcodegen generate
open SecretVault.xcodeproj
```

In Xcode: scheme **SecretVault**, destination **My Mac**, ▶ Run. For iPhone/iPad, pick scheme
**SecretVaultiOS** and a simulator or your connected device. A free Personal Team signs device
builds for 7 days; turn on Developer Mode on the device and trust the developer profile in
Settings ▸ General ▸ VPN & Device Management. Keep the same team for every build
(ADR-014) — a different team or bundle ID can't read the existing vault key.

Command-line build:

```bash
xcodebuild -project SecretVault.xcodeproj -scheme SecretVault -configuration Debug build
xcodebuild -project SecretVault.xcodeproj -scheme SecretVaultiOS -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The version is `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `App/project.yml`. Raise it with
every build you install, so About Secret Vault tells installs apart.

## Install a Release build

```bash
zsh scripts/install-release.sh <Team ID>            # builds, verifies, installs to /Applications
zsh scripts/install-release.sh <Team ID> --verify-only
```

The script refuses to install if the signature is invalid or the build has the debugger
(`get-task-allow`) or any network entitlement, or lacks the sandbox, hardened runtime or Keychain
group. Debug builds always carry `get-task-allow`; don't keep real secrets in a Debug build.
Debug and Release share the bundle ID, team and Keychain group, so they open the same vault.

## 3. Run the hardware self-tests (MAC-P01…P12)

Launch the app ▸ **Settings ▸ Developer tools…** (asks for Touch ID every time) ▸ **Start over**, then run
the tests in order. Follow [mac-poc-acceptance.md](../testing/mac-poc-acceptance.md). Each result
is also written to the unified log (subsystem `com.rakinsadaftab.secretvault`, category `auth`,
lines starting `poc:`; no key material), and saved to `poc-evidence.json` in the vault folder.

## Where things are

| What | Path |
|---|---|
| Vault file | `~/Library/Containers/com.rakinsadaftab.secretvault/Data/Library/Application Support/SecretVault/vault.svdb` |
| PoC evidence | same folder, `poc-evidence.json` |
| Keychain items | Data Protection Keychain, service `com.rakinsadaftab.secretvault.vault-root-key` (PoC: `…secretvault.poc`) — not shown in Keychain Access |

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| "not signed with a Keychain entitlement (errSecMissingEntitlement)" | Set `SV_TEAM_ID`, regenerate, select the team under Signing & Capabilities |
| Unlock always shows *Recovery required* after re-signing | Team or bundle ID changed (ADR-014). Restore from backup |
| "Touch ID on this Mac has changed" | Fingerprints were added or removed. Read the warning; if it was you, confirm with the recovery phrase (ADR-021) |
| Touch ID prompt never appears | Fixed in 0.2.x: the request is shown inside the window. If you're still on an older build, the system dialog may be on another Space (full screen) |
| `xcodegen: command not found` | `brew install xcodegen` |
| Tests fail to find fixtures | Run `swift test` from the repository root |
