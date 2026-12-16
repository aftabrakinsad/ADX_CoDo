#!/usr/bin/env python3
"""Generates interoperability fixtures for Tests/SecretVaultCoreTests/Fixtures.

All secrets here are synthetic. Re-running produces new random salts and nonces;
expected.json is regenerated to match.
"""
import hashlib
import json
import os
import sys

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

sys.path.insert(0, os.path.dirname(__file__))
import sv_reference as ref  # noqa: E402
from argon2.low_level import Type, hash_secret_raw  # noqa: E402

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)

PHRASE = "abacus zoom staple ladder violin nephew"
VAULT_ID = bytes.fromhex("5ec2e7a0000000000000000000000001")
VRK = bytes.fromhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
T0 = 1_796_000_000_000  # ms


def rid(n):
    return bytes.fromhex("%032x" % (0xA0000000000000000000000000000000 + n))


def base(n, kind, title, payload, **extra):
    r = {
        "id": rid(n), "v": 1, "kind": kind, "title": title, "payload": payload,
        "notes": extra.get("notes", ""), "tags": extra.get("tags", []),
        "fields": extra.get("fields", []), "created": T0 + n, "updated": T0 + n + 5,
        "rev": extra.get("rev", 1), "origin": VAULT_ID,
    }
    if "deleted" in extra:
        r["deleted"] = extra["deleted"]
    return r


PASSWORD = "  pässwörd\twith spaces  "
NFD_TITLE = "Café notes"
SSH_KEY = "-----BEGIN OPENSSH PRIVATE KEY-----\nc3ludGhldGljLWZpeHR1cmUtbm90LWEtcmVhbC1rZXk=\n-----END OPENSSH PRIVATE KEY-----\n"

records = [
    base(1, "password", "GitHub (synthetic)",
         {"username": "octo@example.com", "password": PASSWORD, "website": "https://github.com"},
         tags=["dev", "work"],
         fields=[{"id": rid(101), "label": "PIN", "value": "0042", "concealed": True}]),
    base(2, "secure_note", NFD_TITLE, {"content": "line one\nline two\n\n☃"}),
    base(3, "recovery_codes", "Discord codes",
         {"codes": [{"id": rid(201), "value": "ABCD-1234", "used": False},
                    {"id": rid(202), "value": "EFGH-5678", "used": True},
                    {"id": rid(203), "value": " spaced code ", "used": False}]}),
    base(4, "totp", "RFC 6238 SHA1",
         {"secret": b"12345678901234567890", "algorithm": "SHA1", "digits": 8, "period": 30,
          "issuer": "Example", "account": "alice@example.com"}),
    base(5, "ssh_private_key", "Build server", {"keyText": SSH_KEY, "publicKey": "ssh-ed25519 AAAA synthetic"}),
    base(6, "api_key", "Old token", {"provider": "ExampleCloud", "key": "sk_test_synthetic_0001", "environment": "staging"},
         rev=3, deleted=T0 + 100),
]

snapshot = {"v": 1, "sourceVault": VAULT_ID, "exportedAt": T0 + 1000, "vaultRevision": 7, "records": records}

std = ref.seal_backup(snapshot, PHRASE, profile_id=1)
fast = ref.seal_backup(snapshot, PHRASE, profile_id=0x7F01)
assert ref.open_backup(std, PHRASE) == snapshot
assert ref.open_backup(fast, PHRASE) == snapshot
open(os.path.join(OUT, "backup-v1-standard.svbackup"), "wb").write(std)
open(os.path.join(OUT, "backup-v1-testprofile.svbackup"), "wb").write(fast)

local = ref.write_local_vault(VRK, VAULT_ID, records, PHRASE, revision=7, created=T0)
open(os.path.join(OUT, "local-v1.svdb"), "wb").write(local)

# Known-answer values computed with independent libraries.
salt = bytes(range(16))
argon_kat = hash_secret_raw(ref.canonical_phrase(PHRASE), salt, type=Type.ID, version=19,
                            memory_cost=65536, time_cost=3, parallelism=4, hash_len=32)
aes_key = bytes.fromhex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308")
aes_iv = bytes.fromhex("cafebabefacedbaddecaf888")
aes_pt = bytes.fromhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39")
aes_aad = bytes.fromhex("feedfacedeadbeeffeedfacedeadbeefabaddad2")
aes_out = AESGCM(aes_key).encrypt(aes_iv, aes_pt, aes_aad)

expected = {
    "phrase": PHRASE,
    "vaultID": VAULT_ID.hex(),
    "vrk": VRK.hex(),
    "recordCount": len(records),
    "trashedCount": 1,
    "vaultRevision": 7,
    "exportedAt": T0 + 1000,
    "passwordRecordID": rid(1).hex(),
    "passwordUTF8Hex": PASSWORD.encode().hex(),
    "nfdTitleRecordID": rid(2).hex(),
    "nfdTitleUTF8Hex": NFD_TITLE.encode().hex(),
    "sshRecordID": rid(5).hex(),
    "sshKeyUTF8Hex": SSH_KEY.encode().hex(),
    "totpRecordID": rid(4).hex(),
    "argon2idProfile1": {"saltHex": salt.hex(), "outputHex": argon_kat.hex()},
    "aesGcmTestCase16": {"ciphertextHex": aes_out[:-16].hex(), "tagHex": aes_out[-16:].hex()},
    "files": {
        name: hashlib.sha256(open(os.path.join(OUT, name), "rb").read()).hexdigest()
        for name in ("backup-v1-standard.svbackup", "backup-v1-testprofile.svbackup", "local-v1.svdb")
    },
}
json.dump(expected, open(os.path.join(OUT, "expected.json"), "w"), indent=2)
print(json.dumps(expected["aesGcmTestCase16"]), expected["argon2idProfile1"]["outputHex"])
