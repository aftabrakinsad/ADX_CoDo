# Residual risks (accepted, documented)

These are limits of the platform or of a single-user offline design. They are stated plainly so the
vault is not trusted for more than it does.

1. **Compromised device.** Malware with sufficient privileges (root, accessibility, screen recording,
   kernel) can read secrets while the vault is unlocked or as you type them, including the recovery
   phrase typed on the fingerprint-change screen. The screen warns about exactly this.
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
7. **Phrase guessing.** Backups, and the re-link section of a copied vault file, can be attacked
   offline. With 6 EFF words (~77.5 bits) and Argon2id (64 MiB for backups, 256 MiB for the re-link
   section) this is impractical, but only if the phrase is random and secret.
8. **Device clock.** TOTP codes and the 30-day Trash expiry depend on the Mac's clock.
9. **Passwords and 2FA seeds together.** Storing both in one vault removes the independence of the
   second factor if the vault is compromised.
10. **Deleted data in old backups.** Purging removes items from the vault and future backups only.
11. **SSD erasure.** Not guaranteed; relies on key destruction.
12. **Signing identity.** Changing the Apple team or bundle ID makes the Keychain item unreachable;
    restore from backup.
13. **iPhone and iPad not hardware-tested.** The app builds and every screen was reviewed in the
    Simulator, but Face ID, the Keychain and file handling haven't been exercised on a real device.
14. **Re-link slow-down can be reset.** The wrong-phrase counter lives in a plain file next to the
    vault; anyone who can modify the app's folder can reset it. The Argon2id cost per guess is the
    real protection.
15. **Enrollment-change detection relies on a marker.** macOS 27.2.1 reports a changed enrollment as
    a plain authentication failure; the app recognises it by comparing a hash of the biometric
    enrollment state. If the system stops providing that state, the owner sees repeated failures and
    restores from a backup instead.
16. **Advisory enrollment marker.** The hash of the enrollment state is stored readable in the vault
    file. It reveals only whether the enrollment changed, and it grants nothing.
