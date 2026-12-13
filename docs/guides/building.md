# Building and running

## Requirements

* Apple silicon Mac with Touch ID, macOS 14 or later (developed for macOS Golden Gate 27.2).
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
cd ADX_CoDo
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

In Xcode: scheme **SecretVault**, destination **My Mac**, ▶ Run. Keep the same team for every build
(ADR-014) — a different team or bundle ID can't read the existing vault key.

Command-line build:

```bash
xcodebuild -project SecretVault.xcodeproj -scheme SecretVault -configuration Debug build
```

## Install a Release build

```bash
zsh scripts/install-release.sh <Team ID>            # builds, verifies, installs to /Applications
zsh scripts/install-release.sh <Team ID> --verify-only
```

The script refuses to install if the signature is invalid or the build has the debugger
(`get-task-allow`) or any network entitlement, or lacks the sandbox, hardened runtime or Keychain
group. Debug builds always carry `get-task-allow`; don't keep real secrets in a Debug build.
Debug and Release share the bundle ID, team and Keychain group, so they open the same vault.

## 3. Run the Milestone 1 hardware tests

Launch the app ▸ create a vault (or skip to Settings if one exists) ▸ **Settings ▸ Security
diagnostics and Touch ID tests**. Follow [mac-poc-acceptance.md](../testing/mac-poc-acceptance.md).
Copy `poc-evidence.json` from the vault folder into `docs/testing/evidence/<date>-<commit>/`.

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
| `xcodegen: command not found` | `brew install xcodegen` |
| Tests fail to find fixtures | Run `swift test` from the repository root |
