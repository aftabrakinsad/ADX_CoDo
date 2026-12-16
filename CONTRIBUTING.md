# Contributing to Secret Vault

Thanks for your interest. Secret Vault protects people's passwords and keys, so contributions are welcome,
but they're held to a careful standard. This page explains how to help and what a change needs.

## Ways to help

- **Report a bug.** Open an issue with the *Bug report* form. Use made-up data only.
- **Report a security problem privately.** Follow [SECURITY.md](SECURITY.md), and never open a public issue
  for one.
- **Suggest a feature.** Use the *Feature request* form. Secret Vault stays offline by design, so ideas that
  need accounts, servers or sync are out of scope ([F28](docs/features/F28-deferred-features-and-scope-limitations.md)).
- **Test on your devices.** Reports from Macs, iPhones and iPads with different OS versions, sizes and
  accessibility settings help a lot. The [release checklist](docs/guides/release-checklist.md) lists what
  still needs checking.
- **Review the security code.** An independent review of `Sources/SecretVaultCore` and
  `Sources/SecretVaultApple` is the biggest open item before 1.0. Start with the
  [security architecture](docs/architecture/security-architecture.md).
- **Improve the docs**, including fixing anything unclear in the [user guide](docs/guides/user-guide.md).
- **Star the repository or share it** so more people can find, test and review it.

## Ground rules

1. **Never put real secrets anywhere:** not in issues, pull requests, tests, screenshots or logs. Use
   obviously fake values (`EXAMPLE-…`, `not-a-real-secret`).
2. **Don't weaken security** for convenience. Examples: an unprotected Keychain fallback, a password
   instead of Touch ID / Face ID, network access, or secrets in logs. A change that touches keys,
   cryptography, file formats, authentication or storage needs an
   [architecture decision record](docs/adr/README.md) explaining it.
3. **No new dependencies** without discussing it in an issue first. The app has no third-party Swift
   packages on purpose.
4. Be respectful and assume good intent.

## Making a change

1. For anything bigger than a small fix, open an issue first so we can agree on the approach.
2. Fork the repository and create a branch from `master`.
3. Build and test (details in the [building guide](docs/guides/building.md)):
   ```bash
   swift test
   cd App && SV_TEAM_ID=<your Team ID> xcodegen generate && open SecretVault.xcodeproj
   ```
   The DEBUG-only demo mode (`-SVDemo <screen>`) shows every screen with made-up data. Use it for
   screenshots.
4. Keep the docs in step with the code. Update the feature spec in `docs/features/`, the user guide if
   the behaviour changed, and `CHANGELOG.md`.
5. Open a pull request and fill in its checklist.

Pull requests are merged with a merge commit (not squashed), because the test evidence cites individual
commits.

## Licence

By contributing, you agree that your contribution is licensed under the project's [MIT License](LICENSE).
