# Secret Vault — user guide

Secret Vault keeps passwords, API keys, 2FA recovery codes, SSH keys, notes and authenticator (TOTP)
seeds encrypted on your Mac, iPhone or iPad. Only your fingerprint or face opens it; your device
password can't. Nothing is ever sent over the network.

**Until the [release checklist](release-checklist.md) is complete, keep your existing backup for
anything critical.** Use Secret Vault alongside it, not instead of it.

## Setting up

1. Open Secret Vault and check the security panel: Touch ID or Face ID set up, app signed, no
   network.
2. Choose **Create a new vault**. Six random words appear: your **recovery phrase**. Write them on
   paper, in order, and keep the paper away from the device. Don't photograph them or save them
   digitally. You can't choose your own words; random ones are far harder to guess.
3. Type the three words it asks for. The vault is created and opens with Touch ID or Face ID.

Every vault has its own phrase. Someone else who installs Secret Vault gets their own, and neither
phrase opens the other's vault or backups.

## Everyday use

* **Unlock:** the lock screen asks for Touch ID or Face ID by itself. On the Mac the request appears
  inside the window, so it can't get lost behind other windows or desktops. If you cancel, press
  **Unlock** when you're ready.
* **Add an item:** **+** in the toolbar, then pick a type. Values are saved exactly as typed.
* **See a secret:** **Reveal**. It needs your fingerprint or face, unless you used it in the last
  30 seconds (configurable), and hides again after 30 seconds.
* **Edit:** **Edit** always asks for your fingerprint or face first. That one check covers saving.
* **Copy:** on the Mac, off by default; turn it on in **Settings ▸ Clipboard**. Copies clear after a
  delay if nothing else was copied since, and Universal Clipboard may share them with your other
  Apple devices. On iPhone and iPad copies stay on that device and expire automatically.
* **2FA codes:** add an *Authenticator* item with the setup key or an `otpauth://` link, then
  **Show code**.
* **Recovery codes:** paste the whole list; tick codes as you use them (each tick asks for your
  fingerprint or face).
* **Delete:** **Move to Trash** asks for your fingerprint or face. Items stay in the Trash, still
  encrypted, for 30 days. Restore them any time, or delete them permanently.
* **Lock:** ⌃⌘L on the Mac, or just switch apps. It also locks when the device sleeps or after the
  idle timeout. iPhone and iPad lock when you leave the app.
* **Any window size:** make the Mac window as small as you like. The sidebar moves into the
  **Vault** menu, then the list and details become one column with a Back button.

## What always asks for your fingerprint or face

Editing, moving to the Trash, ticking recovery codes, permanent deletion, export, changing settings,
rotating the key, **Security Diagnostics** and **Developer Tools**. Revealing and copying can reuse
a check for a short time you choose in Settings (0–5 minutes).

## Backups (important)

Your vault key can't leave this device. If the device is lost, **only an encrypted backup and your
recovery phrase can bring your data back.**

* An orange banner appears whenever you have changes that aren't backed up.
* **Export Backup…** asks for your phrase, then where to save the file. Keep copies in at least one
  place other than this device, such as a USB drive. Cloud folders work, but the file then leaves
  your devices and its safety rests on your phrase.
* **Recovery Drill…** proves a backup opens with the phrase on your paper. Do one after setup and
  every few months.

## If your fingerprints or Face ID change

Adding or removing a fingerprint, or setting up Face ID again, locks the vault for good: this is what
stops someone who knows your device password from adding their own finger. Secret Vault shows
**"Touch ID on this Mac has changed"**:

1. **Read the warning first.** If you didn't make the change, someone may know your device password.
   **Don't type your recovery phrase on this device.** Change the password, check Touch ID or Face ID
   in Settings, and restore your backup on a device you trust.
2. **If it was you**, type your six words and press **Confirm It's Me**. Nothing is lost: the vault
   gets a new key linked to your current fingerprints, and the change is saved in its history. Then
   unlock as usual.

Wrong phrases are refused; after three, each try waits longer. **Restore from backup instead…** is
always there too.

Vaults made before version 0.3 need this turned on once: use the banner in the item list, or
**Settings ▸ If Touch ID changes ▸ Turn On…** (Touch ID, then your phrase).

## Privacy and legal

**Settings → About & Legal** (or *Privacy, licence and credits* on the first screen) shows the version,
what the app does with your data (nothing leaves your device), the no-warranty notice, the MIT licence and
the credits for the software and word list it uses. The full policy is in [PRIVACY.md](../../PRIVACY.md).
To report a security problem privately, see [SECURITY.md](../../SECURITY.md).

## If something goes wrong

* **"Recovery required" without the fingerprint screen:** the vault key isn't available on this
  device (for example after changing the app's signing team). Choose **Restore from backup**.
* **"Integrity check failed":** the vault file was damaged or modified. Restore from backup. The
  damaged file is kept.
* **New device:** install Secret Vault and choose **Restore from a backup…** on the first screen.

Details: [recovery runbook](recovery-runbook.md).
