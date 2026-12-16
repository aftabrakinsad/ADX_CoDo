# SV-LOCAL-1 — On-device vault format

Status: **frozen for v1** · Implementations: `Sources/SecretVaultCore/Local/LocalVault.swift`, `Manifest.swift`; `tools/reference/sv_reference.py` (writer) · Fixture: `Tests/SecretVaultCoreTests/Fixtures/local-v1.svdb`

The vault is one file, `vault.svdb`, in the app's sandboxed Application Support folder
(`~/Library/Containers/com.rakinsadaftab.secretvault/Data/Library/Application Support/SecretVault/`).
It is created with mode `0600`, flagged *excluded from backup*, and replaced only by atomic rename.

## 1. Keys

| Name | Derivation |
|---|---|
| VRK (vault root key) | 32 random bytes; stored only in the Keychain (ADR-002) |
| Record key | `HKDF-SHA-256(IKM = VRK, salt = vaultID, info = "SecretVault/SV-LOCAL-1/record" ‖ recordID)` |
| Manifest key | `HKDF-SHA-256(IKM = VRK, salt = vaultID, info = "SecretVault/SV-LOCAL-1/manifest")` |

Every encryption uses a fresh random 96-bit nonce. Per-record keys mean nonce collisions would need
two encryptions of the same record under the same key, keeping the GCM bound far out of reach.

## 2. File layout (big-endian)

```
header   (32)  "SVLOC001" | version u16 = 1 | suite u16 = 1 | flags u16 | keyGeneration u16 | vaultID (16)
[re-link]      present only when flags bit 0 is set — see §8
manifest       nonce (12) | ctLen u32 | ciphertext | tag (16)
count    u32
count ×        recordID (16) | nonce (12) | ctLen u32 | ciphertext | tag (16)     ; sorted by recordID
```

No trailing bytes. Limits: file ≤ 512 MiB, ≤ 20 000 records, record ciphertext ≤ 1 MiB, manifest ≤ 8 MiB.

`flags`: bit 0 = re-link section present (ADR-021). Any other bit set → the file is rejected.
The header (flags included) is part of every AAD, so adding or removing the section changes every
ciphertext.

`keyGeneration` names the Keychain item that holds the VRK (account `"<vaultID hex>-g<generation>"`);
it increases on key rotation (ADR-016).

## 3. Authentication

| Item | AAD |
|---|---|
| Manifest | `"SecretVault/SV-LOCAL-1/manifest"` ‖ header (32 bytes) |
| Record | `"SecretVault/SV-LOCAL-1/record"` ‖ header (32 bytes) ‖ recordID |

The manifest lists every record with `digest = SHA-256(recordID ‖ nonce ‖ ciphertext ‖ tag)`.
Opening the vault requires, in order: valid header; manifest tag verifies; record count equals the
manifest; no duplicate IDs; every manifest entry present with matching digest; every record tag
verifies and its decrypted `id` equals the envelope ID; no records outside the manifest.
Any failure → **integrity error** (the app shows the recovery screen; nothing is auto-repaired).

This detects modified, substituted (older valid copy of one record), removed and added records.
It does **not** detect replacement of the whole file with an older valid copy (ADR-010).

## 4. Record encoding (shared with SV-BACKUP-1)

Deterministic CBOR map:

| Key | Type | Notes |
|---|---|---|
| `id` | bytes(16) | random, opaque |
| `v` | uint | record schema `1` |
| `kind` | text | `password`, `api_key`, `recovery_codes`, `ssh_private_key`, `secure_note`, `totp` |
| `title` | text | |
| `payload` | map | kind-specific, below |
| `notes` | text | may be empty |
| `tags` | array of text | |
| `fields` | array of `{id: bytes(16), label: text, value: text, concealed: bool}` | custom fields |
| `created`, `updated` | int | Unix ms |
| `rev` | uint | ≥ 1, increments per saved change |
| `deleted` | int | **optional**; present ⇒ in Trash since that time |
| `origin` | bytes(16) | vault where the record was created |

Payloads:

| kind | Fields |
|---|---|
| password | `username`, `password`, `website` (text) |
| api_key | `provider`, `key`, `environment` (text) |
| recovery_codes | `codes`: array of `{id: bytes(16), value: text, used: bool}` |
| ssh_private_key | `keyText`, `publicKey` (text) |
| secure_note | `content` (text) |
| totp | `secret` (bytes, decoded Base32), `algorithm` (`SHA1`/`SHA256`/`SHA512`), `digits` (6–8), `period` (10–300), `issuer`, `account` (text) |

Text values are stored byte-for-byte as entered: no trimming, case-folding or Unicode
normalisation (SEC-12). Comparison for import/merge uses the encoded bytes, not string equality.

## 5. Strict CBOR profile

Accepted: unsigned/negative integers, byte strings, UTF-8 text, arrays, maps with text keys,
`false`/`true`/`null`. Rejected: floats, tags, `undefined`, indefinite lengths, non-shortest integer
encodings, map keys out of canonical order or duplicated, invalid UTF-8, nesting deeper than 16,
lengths that exceed the remaining input, trailing bytes, and any field not in the schema.

## 6. Manifest

Deterministic CBOR map: `v` (1), `revision` (content revision; changes only when records change),
`created`, `records` (sorted `{id, digest}`), `phraseVerifierKey` (32 random bytes),
`phraseVerifier` (HMAC-SHA-256 of the canonical recovery phrase under that key), optional
`lastExport` `{revision, at}`, optional `lastDrill`, `settings`
`{idleTimeout, revealGrace, macClipboard, clipboardClear}`, `events` (last 200 `{at, type}`; never secrets).

The phrase verifier only lets the app tell you a re-typed phrase is wrong *before* writing an
unopenable backup. It is readable only after unlocking (it is inside the encrypted manifest) and is
independent of the VRK so that key rotation keeps it valid.

## 7. Writes

Every change is one atomic save: build the complete new file in memory, write it to a temporary
file in the same folder (mode 0600), `fsync`, `rename` over `vault.svdb`, `fsync` the folder. Only
changed records are re-encrypted. On any failure the temporary file is removed and both the file and
the in-memory state stay at the previous version (test: `testCrashConsistencyAtEveryWriteStep`).


## 8. Re-link section (flags bit 0, ADR-021)

Lets the owner link the vault to a changed fingerprint / Face ID enrollment with the recovery
phrase, without a backup file. Fixed layout, directly after the header:

```
profile u16                 Argon2id profile (2 = 256 MiB, t3, p4; never read from the file as raw parameters)
salt (16)
phraseWrap   nonce (12) | ciphertext (32) | tag (16)     ; rebindKey
bioLen u8 (0 or 32) | biometry marker (bioLen)
keyWrap      nonce (12) | ciphertext (32) | tag (16)     ; VRK
```

| Value | Derivation / AAD |
|---|---|
| KEK | `HKDF-SHA-256(IKM = Argon2id(phrase, salt, profile), salt, info = "SecretVault/SV-LOCAL-1/rebind-kek" ‖ vaultID)` |
| phraseWrap AAD | `"SecretVault/SV-LOCAL-1/rebind-phrase" ‖ vaultID ‖ profile ‖ salt` (no key generation, so rotation doesn't need the phrase) |
| keyWrap key | `rebindKey` (32 random bytes; also stored in the manifest as `rebindKey`) |
| keyWrap AAD | `"SecretVault/SV-LOCAL-1/rebind-key" ‖ header (32) ‖ bioLen ‖ biometry marker` |

The biometry marker is SHA-256 of the platform's biometric domain state. It is advisory only.

On every open with the VRK: the section is present **iff** the manifest has `rebindKey`, and
`keyWrap` must decrypt under it to exactly the VRK in use. Otherwise → integrity error. `keyWrap`
is re-sealed with a fresh nonce on every save.

Re-link (vault key unavailable): phrase → KEK → rebindKey → VRK → full open and verification
(§3) → phrase verifier check → new VRK under keyGeneration + 1, linked to the current enrollment
→ old Keychain item deleted. Wrong phrases are slowed down (3 free, then 30 s doubling to 1 h).

The Python reference (`tools/reference`) writes flag-0 files only; §8 is covered by the Swift
tests listed in ADR-021.
