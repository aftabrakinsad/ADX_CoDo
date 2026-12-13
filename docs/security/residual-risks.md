# Residual risks (accepted, documented)

These are limits of the platform or of a single-user offline design. They are stated plainly so the
vault is not trusted for more than it does.

1. **Compromised Mac.** Malware with sufficient privileges (root, accessibility, screen recording,
   kernel) can read secrets while the vault is unlocked or as you type them.
2. **Memory.** Decrypted records live in process memory while unlocked. Swift `String`/`Data`
   values and Foundation/SwiftUI internals make copies that cannot be reliably zeroised; `Bytes.wipe`
   is best-effort for buffers the app controls.
3. **Whole-vault rollback.** Replacing `vault.svdb` with an older valid copy is not detected (ADR-010).
4. **Clipboard.** Once copied, other apps and Universal Clipboard may read the value before it is
   cleared. Copying is off by default on macOS for this reason.
5. **Screen capture.** `sharingType = .none` excludes the window from other apps' capture APIs, but
   a camera or privileged capture still works.
6. **Multi-line editors.** Notes, SSH keys and recovery codes use `TextEditor`, not a secure text
   field. Secure Event Input is enabled while the editor sheet is open to block keystroke taps.
7. **Backup guessing.** Backups can be attacked offline. With 6 EFF words (~77.5 bits) and
   Argon2id 64 MiB/3 passes this is impractical, but only if the phrase is random and secret.
8. **Device clock.** TOTP codes and the 30-day Trash expiry depend on the Mac's clock.
9. **Passwords and 2FA seeds together.** Storing both in one vault removes the independence of the
   second factor if the vault is compromised.
10. **Deleted data in old backups.** Purging removes items from the vault and future backups only.
11. **SSD erasure.** Not guaranteed; relies on key destruction.
12. **Signing identity.** Changing the Apple team or bundle ID makes the Keychain item unreachable;
    restore from backup.
13. **Unverified platforms.** iPhone and iPad are not built or tested. Nothing in this repository
    should be read as validated on them.
