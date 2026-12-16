# Recovery runbook

## Before you need it

| When | Do |
|---|---|
| Right after creating the vault | Export a backup; run a recovery drill typing the phrase from paper |
| After adding important items | Export (the banner reminds you) |
| Every 3 months | Recovery drill with your newest backup |
| Before changing Touch ID fingerprints or Face ID, Apple team/signing, or a major OS upgrade | Export + drill |

Keep at least two copies of the latest backup in different places. Keep the phrase on paper,
separate from the backup files.

## Scenario A — fingerprints or Face ID changed ("Touch ID on this Mac has changed")

**First decide whether you made the change.**

*Not you:* someone may know your device password. Don't type the phrase on this device. Change the
device password, remove unknown fingerprints in System Settings ▸ Touch ID & Password (or Face ID on
iPhone/iPad), then restore your newest backup on a device you trust (Scenario B). Treat the device as
compromised until you've checked it.

*You:*

1. On the fingerprint-change screen, type your six words and press **Confirm It's Me**.
2. Unlock with Touch ID / Face ID as usual. Nothing is lost; the vault now has a new key bound to
   your current fingerprints, and its history shows *change noticed* and *change confirmed*.
3. Export a fresh backup.

If the phrase is refused three times, each further try waits longer (30 s doubling to 1 h). If you
can't confirm, use **Restore from backup instead…** (Scenario A2).

## Scenario A2 — "Recovery required" (no re-link available)

For vaults without fingerprint-change protection, or when the key is unavailable for another reason
(for example a different signing team):

1. On the Recovery screen choose **Restore from backup…**.
2. Pick your newest `.svbackup`, type the phrase, **Restore**.
3. Unlock with Touch ID. The old vault file was renamed `vault-replaced-<time>.svdb`; delete it
   from the vault folder once you're satisfied.
4. Export a fresh backup (the restored vault has a new key and vault ID).

## Scenario B — new or replacement Mac, iPhone or iPad

1. Build/install Secret Vault (the same signing team as before isn't required for restore).
2. First screen ▸ **Restore from a backup…** ▸ choose file ▸ phrase ▸ **Restore**.
3. Unlock, check items, export a new backup.

## Scenario C — "Integrity check failed"

Do not keep using the file. Restore as in Scenario A2. Keep the damaged file if you want to
investigate (`tools/reference/sv_reference.py` can't open local vaults without the Keychain key).

## Scenario D — the app itself is unavailable

`tools/reference/sv_reference.py decrypt backup.svbackup` decrypts a backup with the phrase on any
computer with Python 3 and `pip install argon2-cffi cbor2 cryptography`. It prints all secrets to the
terminal. Use only on a trusted, offline machine, and clear the terminal afterwards.

## What cannot be recovered

* Changes made after your newest backup, if the vault itself is lost. (A fingerprint change alone
  loses nothing if you confirm with the phrase.)
* Anything, if both the phrase and every usable vault are lost. There is no reset.

## Full drill on a second Mac (release gate BACKUP-01)

On a second Mac (or a new macOS user account on the same Mac): build the app, restore the latest
backup, compare item counts and spot-check three items of different types, then delete that
vault (Settings ▸ Delete this vault). Record the result in `docs/testing/evidence/`.
