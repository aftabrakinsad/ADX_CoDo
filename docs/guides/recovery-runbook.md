# Recovery runbook

## Before you need it

| When | Do |
|---|---|
| Right after creating the vault | Export a backup; run a recovery drill typing the phrase from paper |
| After adding important items | Export (the banner reminds you) |
| Every 3 months | Recovery drill with your newest backup |
| Before changing Touch ID fingerprints, Apple team/signing, or macOS major upgrade | Export + drill |

Keep at least two copies of the latest backup in different places. Keep the phrase on paper,
separate from the backup files.

## Scenario A — fingerprints changed / "Recovery required"

1. On the Recovery screen choose **Restore from backup…**.
2. Pick your newest `.svbackup`, type the phrase, **Restore**.
3. Unlock with Touch ID. The old vault file was renamed `vault-replaced-<time>.svdb`; delete it
   from the vault folder once you're satisfied.
4. Export a fresh backup (the restored vault has a new key and vault ID).

## Scenario B — new or replacement Mac

1. Build/install Secret Vault (same team signing as before isn't required for restore).
2. First screen ▸ **Restore from a backup…** ▸ choose file ▸ phrase ▸ **Restore**.
3. Unlock, check items, export a new backup.

## Scenario C — "Integrity check failed"

Do not keep using the file. Restore as in Scenario A. Keep the damaged file if you want to
investigate (`tools/reference/sv_reference.py` can't open local vaults without the Keychain key).

## Scenario D — the app itself is unavailable

`tools/reference/sv_reference.py decrypt backup.svbackup` decrypts a backup with the phrase on any
computer with Python 3 and `pip install argon2-cffi cbor2 cryptography`. It prints all secrets to the
terminal. Use only on a trusted, offline machine, and clear the terminal afterwards.

## What cannot be recovered

* Changes made after your newest backup, if the vault itself is lost.
* Anything, if both the phrase and every usable vault are lost. There is no reset.

## Full drill on a second Mac (release gate BACKUP-01)

On a second Mac (or a new macOS user account on the same Mac): build the app, restore the latest
backup, compare item counts and spot-check three items of different types, then delete that
vault (Settings ▸ Delete this vault). Record the result in `docs/testing/evidence/`.
