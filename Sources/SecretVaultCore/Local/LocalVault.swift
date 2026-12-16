import CryptoKit
import Foundation

/// SV-LOCAL-1 — the on-disk vault (see docs/protocol/SV-LOCAL-1.md).
///
/// File layout (big-endian):
///   header (32)   "SVLOC001" | version u16 | suite u16 | flags u16 | keyGeneration u16 | vaultID (16)
///   [re-link]     only when flags has bit 0 set — see RebindSection / SV-LOCAL-1 §8
///   manifest      nonce (12) | ctLen u32 | ciphertext | tag (16)
///   count u32
///   count ×       recordID (16) | nonce (12) | ctLen u32 | ciphertext | tag (16)
/// No trailing bytes are permitted.
public enum LocalFormat {
    public static let magic = "SVLOC001"
    public static let version: UInt16 = 1
    public static let suiteAES256GCM_HKDFSHA256: UInt16 = 1
    public static let headerLength = 32
    /// Header flag: a fingerprint-change re-link section follows the header (ADR-021).
    public static let flagRebind: UInt16 = 0x0001
    static let knownFlags: UInt16 = flagRebind
    public static let maxRecords = 20_000
    public static let maxFileBytes = 512 * 1_024 * 1_024
    public static let maxManifestCiphertext = 8 * 1_024 * 1_024
    public static let maxRecordCiphertext = RecordLimits.maxEncodedRecordBytes

    static let recordInfo = Data("SecretVault/SV-LOCAL-1/record".utf8)
    static let manifestInfo = Data("SecretVault/SV-LOCAL-1/manifest".utf8)
}

public struct LocalHeader: Equatable, Sendable {
    public let version: UInt16
    public let suite: UInt16
    public let flags: UInt16
    public let keyGeneration: UInt16
    public let vaultID: VaultID

    public init(keyGeneration: UInt16, vaultID: VaultID, flags: UInt16 = 0) {
        self.version = LocalFormat.version
        self.suite = LocalFormat.suiteAES256GCM_HKDFSHA256
        self.flags = flags
        self.keyGeneration = keyGeneration
        self.vaultID = vaultID
    }

    public var hasRebind: Bool { flags & LocalFormat.flagRebind != 0 }

    public var bytes: Data {
        var w = ByteWriter()
        w.appendASCII(LocalFormat.magic)
        w.appendUInt16(version)
        w.appendUInt16(suite)
        w.appendUInt16(flags)
        w.appendUInt16(keyGeneration)
        w.append(vaultID.bytes)
        return w.data
    }

    /// Parses and validates the header. Safe to call before authentication (no key needed).
    public static func parse(_ r: inout ByteReader) throws -> LocalHeader {
        guard try r.read(8) == Array(LocalFormat.magic.utf8) else {
            throw VaultError.malformedInput("not a Secret Vault file")
        }
        let version = try r.readUInt16()
        guard version == LocalFormat.version else {
            throw VaultError.unsupportedVersion("vault format \(version) (this app supports \(LocalFormat.version))")
        }
        let suite = try r.readUInt16()
        guard suite == LocalFormat.suiteAES256GCM_HKDFSHA256 else { throw VaultError.unsafeParameters("cipher suite \(suite)") }
        let flags = try r.readUInt16()
        guard flags & ~LocalFormat.knownFlags == 0 else { throw VaultError.unsafeParameters("unknown flags") }
        let gen = try r.readUInt16()
        let vid = try VaultID(bytes: r.readData(16))
        return LocalHeader(keyGeneration: gen, vaultID: vid, flags: flags)
    }

    /// Reads only the header of a vault file, e.g. to learn which key generation to request.
    public static func read(from url: URL) throws -> LocalHeader {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let data = try fh.read(upToCount: LocalFormat.headerLength) ?? Data()
        var r = ByteReader(data)
        return try parse(&r)
    }

    /// Reads the header and, if present, the re-link section — no key needed.
    public static func readWithRebind(from url: URL) throws -> (LocalHeader, RebindSection?, keyWrap: SealedParts?) {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let data = try fh.read(upToCount: 4_096) ?? Data()
        var r = ByteReader(data)
        let header = try parse(&r)
        guard header.hasRebind else { return (header, nil, nil) }
        let (section, wrap) = try RebindSection.parse(&r)
        return (header, section, wrap)
    }
}

struct RecordEnvelope: Equatable {
    let id: RecordID
    let sealed: SealedParts

    var digest: Data {
        var d = id.bytes
        d.append(sealed.nonce); d.append(sealed.ciphertext); d.append(sealed.tag)
        return KDF.sha256(d)
    }
}

/// Test hook: lets tests simulate a crash at each step of a save.
public enum WriteStep: CaseIterable, Sendable {
    case beforeTempWrite, afterTempWrite, beforeRename, afterRename
}

public protocol WriteFaultInjector: AnyObject {
    func check(_ step: WriteStep) throws
}

public enum AtomicFile {
    /// Write to a temporary file in the same directory, flush it, rename over the
    /// destination, then flush the directory. Readers see the old or the new file, never a mix.
    public static func write(_ data: Data, to url: URL, faults: WriteFaultInjector? = nil) throws {
        let dir = url.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try faults?.check(.beforeTempWrite)
            guard FileManager.default.createFile(atPath: tmp.path, contents: nil,
                                                 attributes: [.posixPermissions: 0o600]) else {
                throw VaultError.writeFailed("could not create temporary file")
            }
            let fh = try FileHandle(forWritingTo: tmp)
            do {
                try fh.write(contentsOf: data)
                try fh.synchronize()
                try fh.close()
            } catch {
                try? fh.close()
                throw error
            }
            try faults?.check(.afterTempWrite)
            try faults?.check(.beforeRename)
            guard rename(tmp.path, url.path) == 0 else {
                throw VaultError.writeFailed("rename failed (errno \(errno))")
            }
            try faults?.check(.afterRename)
            let dfd = open(dir.path, O_RDONLY)
            if dfd >= 0 { fsync(dfd); close(dfd) }
        } catch let e as VaultError {
            try? FileManager.default.removeItem(at: tmp)
            throw e
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw VaultError.writeFailed(error.localizedDescription)
        }
    }
}

/// An opened, decrypted vault. Holds plaintext only while unlocked; drop the instance to lock.
public final class LocalVault {
    public let fileURL: URL
    public private(set) var header: LocalHeader
    public private(set) var manifest: Manifest
    public private(set) var records: [RecordID: VaultRecord]
    private var envelopes: [RecordID: RecordEnvelope]
    private let key: SymmetricKey
    /// Fingerprint-change re-link section (ADR-021); nil when the vault doesn't have one.
    public private(set) var rebind: RebindSection?
    public var faults: WriteFaultInjector?

    private init(fileURL: URL, header: LocalHeader, manifest: Manifest, records: [RecordID: VaultRecord],
                 envelopes: [RecordID: RecordEnvelope], key: SymmetricKey, rebind: RebindSection? = nil) {
        self.fileURL = fileURL
        self.header = header
        self.manifest = manifest
        self.records = records
        self.envelopes = envelopes
        self.key = key
        self.rebind = rebind
    }

    public var vaultID: VaultID { header.vaultID }

    /// Internal: used only to re-read and verify the file just written.
    var keyForVerification: SymmetricKey { key }

    // MARK: Keys

    static func recordKey(_ vrk: SymmetricKey, vaultID: VaultID, recordID: RecordID) -> SymmetricKey {
        KDF.hkdfSHA256(ikm: vrk, salt: vaultID.bytes, info: LocalFormat.recordInfo + recordID.bytes)
    }

    static func manifestKey(_ vrk: SymmetricKey, vaultID: VaultID) -> SymmetricKey {
        KDF.hkdfSHA256(ikm: vrk, salt: vaultID.bytes, info: LocalFormat.manifestInfo)
    }

    /// The verifier key is random and lives only inside the encrypted manifest, so reading it
    /// already requires the vault key. It is independent of the vault key so that key rotation
    /// does not invalidate the verifier.
    static func phraseVerifier(verifierKey: Data, phrase: RecoveryPhrase) -> Data {
        KDF.hmacSHA256(key: SymmetricKey(data: verifierKey), phrase.canonicalData)
    }

    public func phraseMatches(_ phrase: RecoveryPhrase) -> Bool {
        Bytes.constantTimeEqual(Self.phraseVerifier(verifierKey: manifest.phraseVerifierKey, phrase: phrase),
                                manifest.phraseVerifier)
    }

    /// Key-equality check used for Keychain-enforced re-authentication.
    public func keyMatches(_ other: SymmetricKey) -> Bool {
        Bytes.constantTimeEqual(key.rawData(), other.rawData())
    }

    // MARK: Create / open

    public static func create(at url: URL, vaultID: VaultID, key: SymmetricKey, keyGeneration: UInt16,
                              phrase: RecoveryPhrase, settings: VaultSettings = VaultSettings(),
                              rebind: (section: RebindSection, rebindKey: Data)? = nil,
                              faults: WriteFaultInjector? = nil) throws -> LocalVault {
        guard !FileManager.default.fileExists(atPath: url.path) else { throw VaultError.vaultAlreadyExists }
        let now = Clock.nowMillis()
        let verifierKey = try SecureRandom.bytes(32)
        var manifest = Manifest(revision: 0, createdAt: now, entries: [],
                                phraseVerifierKey: verifierKey,
                                phraseVerifier: phraseVerifier(verifierKey: verifierKey, phrase: phrase),
                                lastExport: nil, lastVerifiedDrillAt: nil, settings: settings, events: [])
        manifest.log("vault-created", at: now)
        manifest.rebindKey = rebind?.rebindKey
        let flags = rebind == nil ? 0 : LocalFormat.flagRebind
        let vault = LocalVault(fileURL: url, header: LocalHeader(keyGeneration: keyGeneration, vaultID: vaultID, flags: flags),
                               manifest: manifest, records: [:], envelopes: [:], key: key, rebind: rebind?.section)
        vault.faults = faults
        try vault.writeFile(manifest: manifest, envelopes: [:])
        return vault
    }

    /// Opens and fully verifies the vault. Any authentication, inventory or schema failure
    /// throws `.integrityFailure`; nothing is repaired automatically.
    public static func open(at url: URL, key: SymmetricKey) throws -> LocalVault {
        guard FileManager.default.fileExists(atPath: url.path) else { throw VaultError.vaultNotFound }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attrs[.size] as? NSNumber, size.intValue > LocalFormat.maxFileBytes {
            throw VaultError.resourceLimitExceeded("vault file too large")
        }
        let data = try Data(contentsOf: url)
        return try parse(data, url: url, key: key)
    }

    static func parse(_ data: Data, url: URL, key: SymmetricKey) throws -> LocalVault {
        var r = ByteReader(data)
        let header = try LocalHeader.parse(&r)
        let headerBytes = header.bytes
        var rebind: (section: RebindSection, keyWrap: SealedParts)?
        if header.hasRebind {
            let (section, wrap) = try RebindSection.parse(&r)
            rebind = (section, wrap)
        }

        func readSealed(maxCiphertext: Int) throws -> SealedParts {
            let nonce = try r.readData(AEAD.nonceLength)
            let len = Int(try r.readUInt32())
            guard len <= maxCiphertext else { throw VaultError.resourceLimitExceeded("encrypted item too large") }
            let ct = try r.readData(len)
            let tag = try r.readData(AEAD.tagLength)
            return SealedParts(nonce: nonce, ciphertext: ct, tag: tag)
        }

        let manifestSealed = try readSealed(maxCiphertext: LocalFormat.maxManifestCiphertext)
        let manifestPlain: Data
        do {
            manifestPlain = try AEAD.open(manifestSealed, key: manifestKey(key, vaultID: header.vaultID),
                                          aad: LocalFormat.manifestInfo + headerBytes)
        } catch {
            throw VaultError.integrityFailure("manifest failed authentication")
        }
        let manifest = try Manifest.decode(manifestPlain)
        // The re-link section and the manifest's copy of its key must agree, and the section must
        // unwrap to exactly this vault key — otherwise something has been tampered with.
        switch (rebind, manifest.rebindKey) {
        case (nil, nil): break
        case let (section?, rebindKey?):
            let vrk = try RebindSection.openKeyWrap(section.keyWrap, rebindKey: rebindKey, header: headerBytes,
                                                    biometryHash: section.section.biometryHash)
            guard Bytes.constantTimeEqual(vrk, key.rawData()) else {
                throw VaultError.integrityFailure("re-link section does not match the vault key")
            }
        default:
            throw VaultError.integrityFailure("re-link section and manifest disagree")
        }

        let count = Int(try r.readUInt32())
        guard count <= LocalFormat.maxRecords else { throw VaultError.resourceLimitExceeded("too many records") }
        guard count == manifest.entries.count else {
            throw VaultError.integrityFailure("record count \(count) does not match manifest \(manifest.entries.count)")
        }
        var envelopes: [RecordID: RecordEnvelope] = [:]
        for _ in 0..<count {
            let id = try RecordID(bytes: r.readData(16))
            let sealed = try readSealed(maxCiphertext: LocalFormat.maxRecordCiphertext)
            guard envelopes[id] == nil else { throw VaultError.integrityFailure("duplicate record") }
            envelopes[id] = RecordEnvelope(id: id, sealed: sealed)
        }
        guard r.isAtEnd else { throw VaultError.integrityFailure("unexpected trailing data") }

        var records: [RecordID: VaultRecord] = [:]
        for entry in manifest.entries {
            guard let env = envelopes[entry.id] else { throw VaultError.integrityFailure("record missing from file") }
            guard Bytes.constantTimeEqual(env.digest, entry.digest) else {
                throw VaultError.integrityFailure("record does not match manifest (substituted or modified)")
            }
            let plain: Data
            do {
                plain = try AEAD.open(env.sealed, key: recordKey(key, vaultID: header.vaultID, recordID: entry.id),
                                      aad: LocalFormat.recordInfo + headerBytes + entry.id.bytes)
            } catch {
                throw VaultError.integrityFailure("record failed authentication")
            }
            let record = try RecordCodec.decodeBytes(plain)
            guard record.id == entry.id else { throw VaultError.integrityFailure("record identity mismatch") }
            records[entry.id] = record
        }
        guard Set(envelopes.keys) == Set(records.keys) else {
            throw VaultError.integrityFailure("file contains records not listed in the manifest")
        }
        return LocalVault(fileURL: url, header: header, manifest: manifest, records: records,
                          envelopes: envelopes, key: key, rebind: rebind?.section)
    }

    // MARK: Commit

    /// Applies upserts and permanent removals as one atomic save. Only changed records are
    /// re-encrypted (each with a fresh nonce). On any failure the file and this object are unchanged.
    public func commit(upserts: [VaultRecord], removals: Set<RecordID> = [], event: String? = nil,
                       update: (inout Manifest) -> Void = { _ in }) throws {
        var newEnvelopes = envelopes
        var newRecords = records
        let headerBytes = header.bytes
        for id in removals {
            newEnvelopes[id] = nil
            newRecords[id] = nil
        }
        for record in upserts {
            try RecordValidator.validate(record)
            let plain = RecordCodec.encodeBytes(record)
            guard plain.count <= RecordLimits.maxEncodedRecordBytes else {
                throw VaultError.resourceLimitExceeded("item larger than 1 MiB")
            }
            let sealed = try AEAD.seal(plain, key: Self.recordKey(key, vaultID: header.vaultID, recordID: record.id),
                                       aad: LocalFormat.recordInfo + headerBytes + record.id.bytes)
            newEnvelopes[record.id] = RecordEnvelope(id: record.id, sealed: sealed)
            newRecords[record.id] = record
        }
        guard newRecords.count <= LocalFormat.maxRecords else { throw VaultError.resourceLimitExceeded("too many items") }

        var newManifest = manifest
        // `revision` counts content changes only, so settings or audit-log updates
        // don't make the vault look like it has unbacked changes.
        if !upserts.isEmpty || !removals.isEmpty { newManifest.revision += 1 }
        newManifest.entries = newEnvelopes.values.sorted { $0.id < $1.id }.map { ManifestEntry(id: $0.id, digest: $0.digest) }
        if let event { newManifest.log(event) }
        update(&newManifest)
        try newManifest.settings.validate()

        try writeFile(manifest: newManifest, envelopes: newEnvelopes)
        manifest = newManifest
        envelopes = newEnvelopes
        records = newRecords
    }

    /// Saves manifest-only changes (settings, export markers, audit events).
    public func updateManifest(event: String? = nil, _ update: (inout Manifest) -> Void) throws {
        try commit(upserts: [], event: event, update: update)
    }

    private func writeFile(manifest: Manifest, envelopes: [RecordID: RecordEnvelope]) throws {
        let headerBytes = header.bytes
        var w = ByteWriter()
        w.append(headerBytes)
        switch (header.hasRebind, rebind, manifest.rebindKey) {
        case (false, nil, nil): break
        case let (true, section?, rebindKey?):
            // Re-sealed on every save, so the section always wraps the current key and header.
            let wrap = try RebindSection.sealKeyWrap(vrk: key, rebindKey: rebindKey, header: headerBytes,
                                                     biometryHash: section.biometryHash)
            w.append(section.encode(keyWrap: wrap))
        default:
            throw VaultError.integrityFailure("re-link state is inconsistent")
        }
        let m = try AEAD.seal(manifest.encode(), key: Self.manifestKey(key, vaultID: header.vaultID),
                              aad: LocalFormat.manifestInfo + headerBytes)
        w.append(m.nonce); w.appendUInt32(UInt32(m.ciphertext.count)); w.append(m.ciphertext); w.append(m.tag)
        let sorted = envelopes.values.sorted { $0.id < $1.id }
        w.appendUInt32(UInt32(sorted.count))
        for e in sorted {
            w.append(e.id.bytes)
            w.append(e.sealed.nonce); w.appendUInt32(UInt32(e.sealed.ciphertext.count))
            w.append(e.sealed.ciphertext); w.append(e.sealed.tag)
        }
        try AtomicFile.write(w.data, to: fileURL, faults: faults)
    }

    // MARK: Key rotation

    /// Re-encrypts every record and the manifest under `newKey` (fresh nonces) and writes the
    /// file atomically. The caller stores `newKey` in the Keychain under `newGeneration` *before*
    /// calling this and deletes the old item afterwards.
    ///
    /// `rebind` replaces the re-link section (used when turning it on, or re-linking after a
    /// fingerprint change); `biometryHash` refreshes the stored enrollment marker. Otherwise the
    /// existing section is kept and re-sealed for the new key.
    public func rekeyed(to newKey: SymmetricKey, newGeneration: UInt16, event: String = "key-rotated",
                        rebind newRebind: (section: RebindSection, rebindKey: Data)? = nil,
                        biometryHash: Data? = nil) throws -> LocalVault {
        var section = newRebind?.section ?? rebind
        var m = manifest
        if let newRebind { m.rebindKey = newRebind.rebindKey }
        if let biometryHash, section != nil { section!.biometryHash = RebindSection.normalised(biometryHash) }
        let flags = section == nil ? 0 : LocalFormat.flagRebind
        let newHeader = LocalHeader(keyGeneration: newGeneration, vaultID: header.vaultID, flags: flags)
        let rotated = LocalVault(fileURL: fileURL, header: newHeader, manifest: m, records: records,
                                 envelopes: [:], key: newKey, rebind: section)
        rotated.faults = faults
        try rotated.commit(upserts: Array(records.values), event: event)
        return rotated
    }
}
