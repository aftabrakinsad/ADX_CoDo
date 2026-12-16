import CryptoKit
import Foundation

/// Versioned Argon2id parameter profiles. Only listed profiles are ever accepted;
/// parameters are never read from the file itself (prevents resource-exhaustion attacks).
public struct KDFProfile: Equatable, Sendable {
    public let id: UInt16
    public let argon2: Argon2Parameters
    public let testOnly: Bool

    /// RFC 9106 second recommended option: 64 MiB, 3 passes, 4 lanes, 32-byte output.
    public static let standardV1 = KDFProfile(
        id: 1, argon2: Argon2Parameters(memoryKiB: 65_536, iterations: 3, lanes: 4, outputLength: 32), testOnly: false)

    /// Fingerprint-change re-link (ADR-021): 4× the memory of standardV1, because this copy sits
    /// next to the vault on the device and is used rarely. 256 MiB, 3 passes, 4 lanes.
    public static let rebindV1 = KDFProfile(
        id: 2, argon2: Argon2Parameters(memoryKiB: 262_144, iterations: 3, lanes: 4, outputLength: 32), testOnly: false)

    /// Cheap profile for unit tests. Rejected unless `BackupOpenOptions.allowTestProfiles` is set.
    public static let testOnlyFast = KDFProfile(
        id: 0x7F01, argon2: Argon2Parameters(memoryKiB: 256, iterations: 1, lanes: 1, outputLength: 32), testOnly: true)

    public static let all: [KDFProfile] = [standardV1, rebindV1, testOnlyFast]

    public static func lookup(_ id: UInt16, allowTest: Bool) throws -> KDFProfile {
        guard let p = all.first(where: { $0.id == id }), !p.testOnly || allowTest else {
            throw VaultError.unsafeParameters("unknown key-derivation profile \(id)")
        }
        return p
    }
}

public struct BackupHeader: Equatable, Sendable {
    public let formatVersion: UInt16
    public let kdfProfileID: UInt16
    public let cipherSuite: UInt16
    public let flags: UInt16
    public let salt: Data          // 16
    public let nonce: Data         // 12
    public let ciphertextLength: UInt64

    var bytes: Data {
        var w = ByteWriter()
        w.appendASCII(BackupFormat.magic)
        w.appendUInt16(formatVersion)
        w.appendUInt16(kdfProfileID)
        w.appendUInt16(cipherSuite)
        w.appendUInt16(flags)
        w.append(salt)
        w.append(nonce)
        w.appendUInt64(ciphertextLength)
        return w.data
    }
}

public struct BackupSnapshot: Equatable, Sendable {
    public static let version: UInt64 = 1
    public let sourceVault: VaultID
    public let exportedAt: Int64
    public let vaultRevision: UInt64
    public let records: [VaultRecord]     // includes trashed records (deletion state)

    public init(sourceVault: VaultID, exportedAt: Int64, vaultRevision: UInt64, records: [VaultRecord]) {
        self.sourceVault = sourceVault
        self.exportedAt = exportedAt
        self.vaultRevision = vaultRevision
        self.records = records.sorted { $0.id < $1.id }
    }
}

public struct BackupOpenOptions: Sendable {
    public var allowTestProfiles = false
    public init(allowTestProfiles: Bool = false) { self.allowTestProfiles = allowTestProfiles }
}

/// SV-BACKUP-1 (see docs/protocol/SV-BACKUP-1.md).
///
///   0–7   "SVBAK001"        8–9   format version (1)    10–11 KDF profile ID
///   12–13 cipher suite (1)  14–15 flags (0)             16–31 Argon2id salt
///   32–43 AES-GCM nonce     44–51 ciphertext length      52…   ciphertext, then 16-byte tag
///
/// AAD = "SecretVault/SV-BACKUP-1" || header (52 bytes). No trailing bytes.
public enum BackupFormat {
    public static let magic = "SVBAK001"
    public static let formatVersion: UInt16 = 1
    public static let suiteAES256GCM: UInt16 = 1
    public static let headerLength = 52
    public static let maxFileBytes = 64 * 1_024 * 1_024
    public static let maxRecords = 20_000
    public static let fileExtension = "svbackup"

    static let aadDomain = Data("SecretVault/SV-BACKUP-1".utf8)
    static let keyInfo = Data("SecretVault/SV-BACKUP-1/backup-key".utf8)

    // MARK: Seal

    public static func seal(_ snapshot: BackupSnapshot, phrase: RecoveryPhrase,
                            profile: KDFProfile = .standardV1) throws -> Data {
        guard snapshot.records.count <= maxRecords else { throw VaultError.resourceLimitExceeded("too many items") }
        let plaintext = encodeSnapshot(snapshot)
        let salt = try SecureRandom.bytes(16)
        let nonce = try SecureRandom.bytes(AEAD.nonceLength)
        let header = BackupHeader(formatVersion: formatVersion, kdfProfileID: profile.id, cipherSuite: suiteAES256GCM,
                                  flags: 0, salt: salt, nonce: nonce, ciphertextLength: UInt64(plaintext.count))
        let key = try deriveKey(phrase: phrase, salt: salt, profile: profile)
        let sealed = try AEAD.seal(plaintext, key: key, aad: aadDomain + header.bytes, nonce: nonce)
        var out = header.bytes
        out.append(sealed.ciphertext)
        out.append(sealed.tag)
        guard out.count <= maxFileBytes else { throw VaultError.resourceLimitExceeded("backup larger than 64 MiB") }
        return out
    }

    // MARK: Open

    /// Structural checks only — no passphrase, no key derivation. Runs before any expensive work.
    public static func preflight(_ data: Data, options: BackupOpenOptions = BackupOpenOptions()) throws -> BackupHeader {
        guard data.count <= maxFileBytes else { throw VaultError.resourceLimitExceeded("backup larger than 64 MiB") }
        guard data.count >= headerLength + AEAD.tagLength else { throw VaultError.malformedInput("file too short") }
        var r = ByteReader(data)
        guard try r.read(8) == Array(magic.utf8) else { throw VaultError.malformedInput("not a Secret Vault backup") }
        let version = try r.readUInt16()
        guard version == formatVersion else {
            throw VaultError.unsupportedVersion("backup format \(version); this app reads format \(formatVersion)")
        }
        let profileID = try r.readUInt16()
        _ = try KDFProfile.lookup(profileID, allowTest: options.allowTestProfiles)
        let suite = try r.readUInt16()
        guard suite == suiteAES256GCM else { throw VaultError.unsafeParameters("cipher suite \(suite)") }
        let flags = try r.readUInt16()
        guard flags == 0 else { throw VaultError.unsafeParameters("unknown flags") }
        let salt = try r.readData(16)
        let nonce = try r.readData(12)
        let ctLen = try r.readUInt64()
        guard ctLen == UInt64(data.count - headerLength - AEAD.tagLength) else {
            throw VaultError.malformedInput("declared length does not match file size (truncated or extended)")
        }
        return BackupHeader(formatVersion: version, kdfProfileID: profileID, cipherSuite: suite, flags: flags,
                            salt: salt, nonce: nonce, ciphertextLength: ctLen)
    }

    public static func open(_ data: Data, phrase: RecoveryPhrase,
                            options: BackupOpenOptions = BackupOpenOptions()) throws -> BackupSnapshot {
        let header = try preflight(data, options: options)
        let profile = try KDFProfile.lookup(header.kdfProfileID, allowTest: options.allowTestProfiles)
        let ct = data.subdata(in: headerLength..<(data.count - AEAD.tagLength))
        let tag = data.subdata(in: (data.count - AEAD.tagLength)..<data.count)
        let key = try deriveKey(phrase: phrase, salt: header.salt, profile: profile)
        let plaintext: Data
        do {
            plaintext = try AEAD.open(SealedParts(nonce: header.nonce, ciphertext: ct, tag: tag), key: key,
                                      aad: aadDomain + header.bytes)
        } catch {
            throw VaultError.wrongRecoveryPhrase
        }
        return try decodeSnapshot(plaintext)
    }

    static func deriveKey(phrase: RecoveryPhrase, salt: Data, profile: KDFProfile) throws -> SymmetricKey {
        var master = try Argon2id.derive(password: phrase.canonicalData, salt: salt, parameters: profile.argon2)
        defer { Bytes.wipe(&master) }
        return KDF.hkdfSHA256(ikm: SymmetricKey(data: master), salt: salt, info: keyInfo)
    }

    // MARK: Snapshot encoding

    static func encodeSnapshot(_ s: BackupSnapshot) -> Data {
        CBOREncoder.encode(.map([
            "v": .unsigned(BackupSnapshot.version),
            "sourceVault": .bytes(s.sourceVault.bytes),
            "exportedAt": .int(s.exportedAt),
            "vaultRevision": .unsigned(s.vaultRevision),
            "records": .array(s.records.map(RecordCodec.encode)),
        ]))
    }

    static func decodeSnapshot(_ data: Data) throws -> BackupSnapshot {
        var limits = CBORLimits()
        limits.maxContainerItems = maxRecords
        var f = try CBORFields(CBORDecoder.decode(data, limits: limits), ctx: "snapshot")
        let v = try f.required("v").asUInt("snapshot.v")
        guard v == BackupSnapshot.version else { throw VaultError.unsupportedVersion("snapshot \(v)") }
        let items = try f.required("records").asArray("snapshot.records")
        guard items.count <= maxRecords else { throw VaultError.resourceLimitExceeded("too many items") }
        var seen = Set<RecordID>()
        var records: [VaultRecord] = []
        for item in items {
            let encoded = CBOREncoder.encode(item)
            guard encoded.count <= RecordLimits.maxEncodedRecordBytes else {
                throw VaultError.resourceLimitExceeded("item larger than 1 MiB")
            }
            let r = try RecordCodec.decode(item)
            guard seen.insert(r.id).inserted else { throw VaultError.duplicateRecordID }
            records.append(r)
        }
        let snap = BackupSnapshot(
            sourceVault: try VaultID(bytes: f.required("sourceVault").asBytes("sourceVault")),
            exportedAt: try f.required("exportedAt").asInt64("exportedAt"),
            vaultRevision: try f.required("vaultRevision").asUInt("vaultRevision"),
            records: records)
        try f.finish()
        return snap
    }
}
