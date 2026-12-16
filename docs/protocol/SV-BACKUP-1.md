# SV-BACKUP-1 — Portable encrypted backup format

Status: **frozen for v1** · Implementations: `Sources/SecretVaultCore/Backup/BackupFormat.swift`, `tools/reference/sv_reference.py` (independent) · Fixtures: `Tests/SecretVaultCoreTests/Fixtures/`

A backup is one file (`.svbackup`) that restores on any supported device with only the file and the
recovery phrase. It never depends on the Keychain or the device that produced it.

## 1. Byte layout

All integers are big-endian. The header is exactly 52 bytes. The file ends immediately after the tag.

| Offset | Size | Field | v1 value |
|---|---|---|---|
| 0 | 8 | Magic | ASCII `SVBAK001` |
| 8 | 2 | Format version | `1` |
| 10 | 2 | KDF profile ID | `1` (see §2) |
| 12 | 2 | Cipher suite ID | `1` = AES-256-GCM, HKDF-SHA-256 |
| 14 | 2 | Flags | `0` (all bits reserved) |
| 16 | 16 | Argon2id salt | random per backup |
| 32 | 12 | AES-GCM nonce | random per backup |
| 44 | 8 | Ciphertext length *L* | must equal `fileSize − 52 − 16` |
| 52 | *L* | Ciphertext | |
| 52+*L* | 16 | GCM tag | |

## 2. Key-derivation profiles

Parameters are **never read from the file**: the file names a profile ID, and only IDs in this table
are accepted. This stops a crafted file from demanding gigabytes of memory.

| ID | Algorithm | Memory | Passes | Lanes | Output | Use |
|---|---|---|---|---|---|---|
| 1 | Argon2id v0x13 | 65 536 KiB (64 MiB) | 3 | 4 | 32 B | production (RFC 9106 §4, second recommended option) |
| 0x7F01 | Argon2id v0x13 | 256 KiB | 1 | 1 | 32 B | unit tests only; rejected unless the opener explicitly allows test profiles |

Profile 1 was chosen per ADR-008. Measured 2026-12-12 on the M4 MacBook Air: median 68.4 ms per
derivation (`testArgon2idProductionProfileBenchmark`; evidence in `docs/testing/evidence/`). Any
change of parameters requires a new profile ID and new fixtures.

## 3. Key schedule

```
phrase    = six lowercase words joined by single spaces (UTF-8)          ; canonical form
master    = Argon2id(password = phrase, salt = header.salt, profile)     ; 32 bytes
backupKey = HKDF-SHA-256(IKM = master, salt = header.salt,
                         info = "SecretVault/SV-BACKUP-1/backup-key", L = 32)
AAD       = "SecretVault/SV-BACKUP-1" || header[0..<52]
ciphertext, tag = AES-256-GCM(backupKey, nonce = header.nonce, plaintext = snapshot, AAD)
```

Input phrases are canonicalised before use: split on any whitespace, lower-cased, rejoined with one
space. Each word must be in the bundled EFF large wordlist (SHA-256 of the newline-joined list:
`abae49761b88f3f1ba31ef944bea1f61b795a3cd7e1cfb7d276ed45bf77967ba`).

## 4. Snapshot (plaintext)

Deterministic CBOR (RFC 8949 §4.2.1) map with text keys:

| Key | Type | Meaning |
|---|---|---|
| `v` | uint | snapshot schema, `1` |
| `sourceVault` | bytes(16) | vault ID that produced the backup |
| `exportedAt` | int | Unix ms |
| `vaultRevision` | uint | content revision at export |
| `records` | array | every record **including Trash**, each encoded as in SV-LOCAL-1 §4 |

## 5. Reader requirements (normative)

Readers MUST, in this order, and before any expensive work:

1. Reject files larger than 64 MiB or shorter than 68 bytes.
2. Check magic; reject format version ≠ 1 with *unsupported version* (newer files are never "best-effort" read).
3. Reject unknown KDF profile IDs, unknown cipher suites, and non-zero flags.
4. Require `L == fileSize − 68` exactly (no truncation, no trailing bytes).
5. Only then derive the key and verify the GCM tag. A tag failure is reported as
   "wrong recovery phrase or modified file"; no plaintext is released.
6. Decode the snapshot with the strict CBOR rules of SV-LOCAL-1 §5 and reject unknown fields.
7. Validate every record (schema + `RecordValidator`) and reject duplicate record IDs; at most 20 000 records, 1 MiB per record.
8. Never modify the destination vault during steps 1–7.

## 6. Writer requirements

Fresh random salt and nonce per backup (from `SecRandomCopyBytes`). After writing, the app re-reads
the file from disk, decrypts it and compares every record before marking the export complete.

## 7. Security notes

* Anyone holding a backup can guess phrases offline. Protection rests on ~77.5 bits of phrase entropy
  and the Argon2id cost; there is no rate limit.
* Rollback: an old backup is a valid backup. Imports show what would change; restoring an old
  backup reverts the vault to that point by design.
* The header is authenticated (AAD), so changing the profile or any header bit fails the tag check.
