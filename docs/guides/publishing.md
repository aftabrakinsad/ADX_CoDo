# Publishing a release on GitHub

How Secret Vault is published, what a release contains today, and what is needed to offer a ready-to-run
download later.

## What a release is today

A **source release**: a git tag on `master` (`vX.Y.Z`), a GitHub Release page with notes, and GitHub's
automatic source archives. No built app is attached, because:

- the app is signed with a personal (free) Apple development team, which runs only on the owner's
  registered Mac, and macOS Gatekeeper blocks downloaded apps that are not notarized;
- iPhone/iPad apps can only be distributed through TestFlight or the App Store;
- the [release checklist](release-checklist.md) is not complete, so releases are marked **pre-release**.

Anyone can build their own copy from the source with their own Apple ID ([building](building.md)).

## One-time repository setup

1. **About (repository description):** "Offline secrets vault for macOS, iPhone and iPad: encrypted on the
   device, opened only with Touch ID / Face ID." Topics: `swift`, `swiftui`, `macos`, `ios`, `security`,
   `encryption`, `password-manager`, `touch-id`, `offline-first`.
2. **Settings → Code security → Private vulnerability reporting: Enable**, so the link in
   [SECURITY.md](../../SECURITY.md) works.
3. Visibility: the About & Legal links (privacy policy, security policy, source) only work for other people
   if the repository is **public**. Before making it public, confirm nothing private is in the history
   (the privacy scan in the 0.4.0 evidence covers the tracked files).

## Cutting a release

1. Work on a branch, open a pull request into `master`, and merge it with **Create a merge commit**. Don't
   squash: the evidence and the changelog cite individual commit IDs.
2. Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `App/project.yml` and date the
   [CHANGELOG](../../CHANGELOG.md) entry in that pull request.
3. Run the tests, the iOS build and `scripts/install-release.sh --verify-only`; commit the logs to
   `docs/testing/evidence/<date>-v<version>/`.
4. On GitHub: **Releases → Draft a new release → Choose a tag** → `vX.Y.Z` → **Create new tag**, target
   `master`. Title `Secret Vault X.Y.Z`. Paste the release notes and tick **Set as a pre-release**.
   Then **Publish release**.

## Later: a ready-to-run download

Requires the Apple Developer Program (US$99 per year):

- **macOS:** sign with a *Developer ID Application* certificate and the hardened runtime, notarize with
  `xcrun notarytool`, staple the ticket, and attach a `.dmg` or `.zip` to the release. Because the
  Keychain access group is a restricted entitlement, the build also needs a Developer ID provisioning
  profile.
- **iPhone/iPad:** distribute through TestFlight or the App Store. App Store Connect needs a privacy-policy
  URL ([PRIVACY.md](../../PRIVACY.md)) and the privacy answers "Data Not Collected".

If the Team ID used for signing changes, the Keychain access group changes with it, so existing installs
can't read their vault key and must restore from a backup once (see [recovery runbook](recovery-runbook.md)).
Check the Team ID before the first signed release and, if it differs, say so in the release notes.
