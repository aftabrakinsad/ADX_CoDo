#!/usr/bin/env python3
"""Independent reference implementation of SV-BACKUP-1 and SV-LOCAL-1.

Written from docs/protocol/*.md using different libraries from the Swift app
(argon2-cffi, cbor2, cryptography). It exists to produce interoperability
fixtures and to let you inspect or recover a backup without the app:

    pip install argon2-cffi cbor2 cryptography
    python3 sv_reference.py inspect  backup.svbackup
    python3 sv_reference.py decrypt  backup.svbackup   # prompts for the recovery phrase

`decrypt` prints secrets to the terminal. Only use it on a trusted machine.
"""
import getpass
import hashlib
import hmac
import json
import os
import struct
import sys

import cbor2
from argon2.low_level import Type, hash_secret_raw
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

BACKUP_MAGIC = b"SVBAK001"
LOCAL_MAGIC = b"SVLOC001"
BACKUP_AAD_DOMAIN = b"SecretVault/SV-BACKUP-1"
BACKUP_KEY_INFO = b"SecretVault/SV-BACKUP-1/backup-key"
LOCAL_RECORD_INFO = b"SecretVault/SV-LOCAL-1/record"
LOCAL_MANIFEST_INFO = b"SecretVault/SV-LOCAL-1/manifest"

KDF_PROFILES = {
    1: dict(memory_cost=65536, time_cost=3, parallelism=4, hash_len=32),
    0x7F01: dict(memory_cost=256, time_cost=1, parallelism=1, hash_len=32),  # tests only
}


def hkdf(ikm, salt, info, length=32):
    return HKDF(algorithm=hashes.SHA256(), length=length, salt=salt, info=info).derive(ikm)


def canonical_phrase(text):
    words = text.lower().split()
    if len(words) != 6:
        raise ValueError("expected 6 words")
    return " ".join(words).encode()


def cbor(obj):
    return cbor2.dumps(obj, canonical=True)


# ---------------------------------------------------------------- SV-BACKUP-1

def backup_key(phrase_bytes, salt, profile_id):
    p = KDF_PROFILES[profile_id]
    master = hash_secret_raw(phrase_bytes, salt, type=Type.ID, version=19, **p)
    return hkdf(master, salt, BACKUP_KEY_INFO)


def backup_header(profile_id, salt, nonce, ct_len):
    return BACKUP_MAGIC + struct.pack(">HHHH", 1, profile_id, 1, 0) + salt + nonce + struct.pack(">Q", ct_len)


def seal_backup(snapshot, phrase_text, profile_id=1, salt=None, nonce=None):
    salt = salt or os.urandom(16)
    nonce = nonce or os.urandom(12)
    plaintext = cbor(snapshot)
    header = backup_header(profile_id, salt, nonce, len(plaintext))
    key = backup_key(canonical_phrase(phrase_text), salt, profile_id)
    ct_and_tag = AESGCM(key).encrypt(nonce, plaintext, BACKUP_AAD_DOMAIN + header)
    return header + ct_and_tag


def parse_backup_header(data):
    if len(data) < 68 or data[:8] != BACKUP_MAGIC:
        raise ValueError("not a Secret Vault backup")
    version, profile_id, suite, flags = struct.unpack(">HHHH", data[8:16])
    if version != 1 or suite != 1 or flags != 0 or profile_id not in KDF_PROFILES:
        raise ValueError("unsupported backup parameters")
    salt, nonce = data[16:32], data[32:44]
    (ct_len,) = struct.unpack(">Q", data[44:52])
    if ct_len != len(data) - 52 - 16:
        raise ValueError("length mismatch")
    return dict(version=version, profile=profile_id, salt=salt, nonce=nonce, ct_len=ct_len)


def open_backup(data, phrase_text):
    h = parse_backup_header(data)
    key = backup_key(canonical_phrase(phrase_text), h["salt"], h["profile"])
    plaintext = AESGCM(key).decrypt(h["nonce"], data[52:], BACKUP_AAD_DOMAIN + data[:52])
    return cbor2.loads(plaintext)


# ----------------------------------------------------------------- SV-LOCAL-1

def local_header(key_generation, vault_id):
    return LOCAL_MAGIC + struct.pack(">HHHH", 1, 1, 0, key_generation) + vault_id


def write_local_vault(vrk, vault_id, records, phrase_text, revision=1, created=0, key_generation=1):
    header = local_header(key_generation, vault_id)
    envelopes = []
    for rec in sorted(records, key=lambda r: r["id"]):
        rid = rec["id"]
        rkey = hkdf(vrk, vault_id, LOCAL_RECORD_INFO + rid)
        nonce = os.urandom(12)
        sealed = AESGCM(rkey).encrypt(nonce, cbor(rec), LOCAL_RECORD_INFO + header + rid)
        ct, tag = sealed[:-16], sealed[-16:]
        digest = hashlib.sha256(rid + nonce + ct + tag).digest()
        envelopes.append((rid, nonce, ct, tag, digest))
    verifier_key = os.urandom(32)
    manifest = {
        "v": 1,
        "revision": revision,
        "created": created,
        "records": [{"id": e[0], "digest": e[4]} for e in envelopes],
        "phraseVerifierKey": verifier_key,
        "phraseVerifier": hmac.new(verifier_key, canonical_phrase(phrase_text), hashlib.sha256).digest(),
        "settings": {"idleTimeout": 60, "revealGrace": 30, "macClipboard": False, "clipboardClear": 30},
        "events": [],
    }
    mkey = hkdf(vrk, vault_id, LOCAL_MANIFEST_INFO)
    mnonce = os.urandom(12)
    msealed = AESGCM(mkey).encrypt(mnonce, cbor(manifest), LOCAL_MANIFEST_INFO + header)
    out = header + mnonce + struct.pack(">I", len(msealed) - 16) + msealed
    out += struct.pack(">I", len(envelopes))
    for rid, nonce, ct, tag, _ in envelopes:
        out += rid + nonce + struct.pack(">I", len(ct)) + ct + tag
    return out


# ------------------------------------------------------------------------ CLI

def _printable(obj):
    if isinstance(obj, bytes):
        return obj.hex()
    if isinstance(obj, dict):
        return {k: _printable(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [_printable(v) for v in obj]
    return obj


def main(argv):
    if len(argv) != 3 or argv[1] not in ("inspect", "decrypt"):
        print(__doc__)
        return 2
    data = open(argv[2], "rb").read()
    h = parse_backup_header(data)
    if argv[1] == "inspect":
        print(json.dumps({"format": h["version"], "kdfProfile": h["profile"], "bytes": len(data)}, indent=2))
        return 0
    phrase = getpass.getpass("Recovery phrase: ")
    print(json.dumps(_printable(open_backup(data, phrase)), indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
