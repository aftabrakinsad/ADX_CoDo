# Security Policy

Secret Vault guards passwords, keys and recovery codes, so security reports are taken seriously and
welcomed.

## Supported versions

| Version | Supported |
|---|---|
| 0.4.x (latest) | Yes |
| Earlier 0.x | No; please update first |
| `legacy/electron-backup-codes` | No; it is an unencrypted, superseded prototype |

## Reporting a vulnerability

**Please don't open a public issue for a security problem.**

Report it privately through GitHub: go to the repository's **Security** tab, then **Report a
vulnerability** ([direct link](https://github.com/aftabrakinsad/secret_vault/security/advisories/new)).
Only the maintainer can see the report.

Please include:

- the version (Settings → About & Legal) and the device and OS version;
- what an attacker needs (physical access, the device password, a backup file, a modified app, …);
- steps to reproduce, ideally with a vault or backup made only of **made-up** data;
- what you expected and what happened.

Never send real secrets, recovery phrases or backup files of real data.

## What to expect

This is a personal open-source project maintained in spare time, so responses are best effort:

- acknowledgement within **7 days**;
- an assessment, and a fix plan for confirmed issues, within **30 days**;
- credit in the release notes once a fix ships, if you'd like it.

Please give a reasonable time for a fix before public disclosure; 90 days is the default.

## Scope

In scope: anything that lets someone read, change, or silently roll back vault contents or backups
without the owner's Touch ID / Face ID or recovery phrase. That includes flaws in the formats
([SV-LOCAL-1](docs/protocol/SV-LOCAL-1.md), [SV-BACKUP-1](docs/protocol/SV-BACKUP-1.md)), the cryptography,
the Keychain usage, the authentication state machine, import parsing, or anything that leaks secrets into
logs, the clipboard, screenshots or OS backups.

Already known and documented, so not new findings:

- the limitations in [residual risks](docs/security/residual-risks.md) (for example, malware running as the
  owner while the vault is unlocked, or whole-file rollback by someone with file-system access);
- the threat-model assumptions in [threat model](docs/security/threat-model.md).

Not in scope: the legacy Electron prototype, social engineering, and attacks that require a jailbroken
device or a compromised operating system kernel.

## How the app is built to be secure

Start with the [security architecture](docs/architecture/security-architecture.md), then the
[ADRs](docs/adr/README.md). Test evidence for each release is in
[docs/testing/evidence](docs/testing/evidence/README.md).
