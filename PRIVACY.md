# Privacy Policy: Secret Vault

**Effective:** 15 December 2026 · **Applies to:** Secret Vault for macOS, iPhone and iPad, version 0.4.0 and later

Secret Vault is an offline app for storing your own secrets. It was built so that **nobody but you,
including its developer, ever has access to what you put in it.** This policy explains exactly what that
means.

## The short version

- **The developer collects nothing.** No account, no sign-up, no analytics, no crash reports, no advertising,
  no tracking of any kind.
- **The app can't use the internet.** It has no network permission (macOS App Sandbox without network
  entitlements), so it cannot send data anywhere even by mistake.
- **Your data stays on your device, encrypted.** Only Touch ID or Face ID on that device can open it.

## What the app stores, and where

| Data | Where it is kept | Who can read it |
|---|---|---|
| Your vault: items, titles, tags, notes, history | One encrypted file in the app's private container on your device | Only you, after Touch ID / Face ID |
| The vault key | Your device's Keychain, device-only, released only by the current Touch ID / Face ID enrollment | Only you, after Touch ID / Face ID |
| Backups you export | Wherever **you** choose to save them, encrypted with your recovery phrase | Anyone with the file **and** your recovery phrase |
| A counter of wrong recovery-phrase attempts | A small file in the app's private container | Contains no secrets |

Everything in the vault is encrypted with AES-256-GCM, including titles and timestamps. Details are in the
[security architecture](docs/architecture/security-architecture.md).

The vault file is excluded from iCloud and device backups by design; you make your own encrypted backups.

## Touch ID and Face ID

Your fingerprint or face is handled entirely by Apple's operating system and Secure Enclave. Secret Vault
never receives it; the system only tells the app whether the check succeeded. To notice when fingerprints or
faces are added or removed, the app keeps a one-way hash of the system's enrollment state, which reveals
nothing about the fingerprints or faces themselves.

## The clipboard

If you copy a secret, it goes on the system clipboard and Secret Vault clears it automatically after a
time you choose. On a Mac, copying is off until you turn it on in Settings. Apple's Universal Clipboard may
pass a copy to your other nearby Apple devices signed in to the same Apple Account; the app can't prevent
that, and the setting explains how to turn Handoff off.

## Logs

Like all apps, Secret Vault's diagnostic messages go to your device's own system log. Its messages contain
only step names and error codes, never item titles, values or your recovery phrase. They stay on your
device unless you choose to share them with Apple (for example through Analytics & Improvements in your
system settings).

## Links

The About & Legal page contains links to this repository. Opening one hands the address to your web
browser; the browser, not Secret Vault, connects to GitHub, and GitHub's own privacy statement applies
there.

## Children

The app collects no data from anyone, of any age.

## Your control

Deleting the app's vault (Settings → Delete this vault) removes the vault file and its key from that device.
Backups you exported are yours and are not affected. Because nothing is ever sent to the developer, there is
no data held anywhere else to request, correct or delete.

## Changes to this policy

Changes are made in this file and recorded in its git history, and any change to what the app collects
would be called out in the [changelog](CHANGELOG.md). The current answer is: nothing.

## Contact

Questions: open an issue at <https://github.com/aftabrakinsad/secret_vault/issues>. Security problems: please
follow [SECURITY.md](SECURITY.md) instead of opening a public issue.
