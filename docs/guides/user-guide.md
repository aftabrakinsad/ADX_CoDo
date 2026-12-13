# Secret Vault — user guide

Secret Vault keeps passwords, API keys, 2FA recovery codes, SSH keys, notes and authenticator (TOTP)
seeds encrypted on your Mac. Only Touch ID opens it. Nothing is sent over the network.

**Until the release checklist is complete, keep using your existing backup for anything critical.**
Use Secret Vault alongside it, not instead of it.

## Setting up

1. Open Secret Vault and check the security panel (Touch ID set up, app signed, no network).
2. Choose **Create a new vault**. Write the six words on paper, in order. Store the paper away from
   the Mac. Don't photograph it or save it digitally.
3. Type the three words it asks for. The vault is created, and Touch ID unlocks it.

## Everyday use

* **Add an item:** **+** in the toolbar, then pick a type. Values are saved exactly as typed.
* **See a secret:** **Reveal** (Touch ID). It hides again after 30 seconds.
* **Copy:** off by default. Turn it on in **Settings ▸ Clipboard**. Copies clear after a delay if
  nothing else was copied since. Universal Clipboard may share copies with your other Apple devices.
* **2FA codes:** add an *Authenticator* item with the setup key or an `otpauth://` link. Click
  **Show code**.
* **Recovery codes:** paste the whole list; tick codes as you use them.
* **Delete:** items go to **Trash** for 30 days. Restore them from Trash, or delete permanently
  (Touch ID).
* **Lock:** ⌃⌘L, or just switch apps. It also locks when the Mac sleeps or after the idle timeout.

## Backups (important)

Your vault key can't leave this Mac. If the Mac is lost, or fingerprints are added or removed,
**only an encrypted backup and your recovery phrase can bring your data back.**

* An orange banner appears whenever you have changes that aren't backed up.
* **Export Backup…** asks for your phrase, then where to save the file. Keep copies in at least one
  place other than this Mac, such as a USB drive. Cloud folders work, but the file then leaves your
  devices and its safety rests on your phrase.
* **Recovery Drill…** proves a backup opens with the phrase on your paper. Do one after setup and
  every few months.

## If something goes wrong

* **"Recovery required":** usually after fingerprint changes. Choose **Restore from backup**.
* **"Integrity check failed":** the vault file was damaged or modified. Restore from backup. The
  damaged file is kept.
* **New Mac:** install Secret Vault, choose **Restore from a backup…** on the first screen.

Details: [recovery runbook](recovery-runbook.md).
