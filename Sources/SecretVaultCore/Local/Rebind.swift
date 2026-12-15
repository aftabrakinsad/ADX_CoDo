import CryptoKit
import Foundation

/// Fingerprint-change re-link (ADR-021, SV-LOCAL-1 §8).
///
/// When the device's biometric enrollment changes, the Keychain item holding the vault key
/// (VRK) becomes unusable. So the vault can be re-linked to the new enrollment without a backup
/// file, the file carries a *re-link section* that needs the recovery phrase:
///
///     rebindKey : 32 random bytes, also stored inside the encrypted manifest
///     phraseWrap: AES-GCM(KEK, rebindKey)   KEK = HKDF(Argon2id(phrase, salt, profile), …)
///     keyWrap   : AES-GCM(rebindKey, VRK)   re-sealed on every save, so key rotation keeps
///                                            working without the phrase
///
/// Opening it from outside needs the phrase (≈77.5 bits, 256 MiB Argon2id per guess); the
/// rebindKey copy inside the manifest is only readable with the VRK. Nothing here can unlock a
/// vault whose phrase you don't know.
public struct RebindSection: Equatable, Sendable {
    public static let saltLength = 16
    public static let keyLength = 32
    public static let biometryHashLength = 32

    public let profileID: UInt16
    public let salt: Data
    public let phraseWrap: SealedParts
    /// SHA-256 of the biometric enrollment state when last linked (0 or 32 bytes). Advisory:
    /// only used to say "your fingerprints changed". Authenticated by `keyWrap`'s AAD.
    public var biometryHash: Data

    static let phraseInfo = Data("SecretVault/SV-LOCAL-1/rebind-phrase".utf8)
    static let keyWrapInfo = Data("SecretVault/SV-LOCAL-1/rebind-key".utf8)
    static let kekInfo = Data("SecretVault/SV-LOCAL-1/rebind-kek".utf8)

    // MARK: Building and opening

    /// Creates a new section for `phrase`, returning it with the fresh random rebind key.
    public static func make(phrase: RecoveryPhrase, vaultID: VaultID, profile: KDFProfile,
                            biometryHash: Data?) throws -> (section: RebindSection, rebindKey: Data) {
        let salt = try SecureRandom.bytes(saltLength)
        let rebindKey = try SecureRandom.bytes(keyLength)
        let kek = try deriveKEK(phrase: phrase, salt: salt, vaultID: vaultID, profile: profile)
        let wrap = try AEAD.seal(rebindKey, key: kek, aad: phraseAAD(vaultID: vaultID, profileID: profile.id, salt: salt))
        let section = RebindSection(profileID: profile.id, salt: salt, phraseWrap: wrap,
                                    biometryHash: normalised(biometryHash))
        return (section, rebindKey)
    }

    /// Recovers the rebind key with the phrase. A wrong phrase throws `.wrongRecoveryPhrase`.
    public func unwrapRebindKey(phrase: RecoveryPhrase, vaultID: VaultID, allowTestProfiles: Bool) throws -> Data {
        let profile = try KDFProfile.lookup(profileID, allowTest: allowTestProfiles)
        let kek = try Self.deriveKEK(phrase: phrase, salt: salt, vaultID: vaultID, profile: profile)
        do {
            let key = try AEAD.open(phraseWrap, key: kek,
                                    aad: Self.phraseAAD(vaultID: vaultID, profileID: profileID, salt: salt))
            guard key.count == Self.keyLength else { throw VaultError.integrityFailure("re-link key length") }
            return key
        } catch VaultError.integrityFailure(let m) {
            throw VaultError.integrityFailure(m)
        } catch {
            throw VaultError.wrongRecoveryPhrase
        }
    }

    static func deriveKEK(phrase: RecoveryPhrase, salt: Data, vaultID: VaultID, profile: KDFProfile) throws -> SymmetricKey {
        var master = try Argon2id.derive(password: phrase.canonicalData, salt: salt, parameters: profile.argon2)
        defer { Bytes.wipe(&master) }
        return KDF.hkdfSHA256(ikm: SymmetricKey(data: master), salt: salt, info: kekInfo + vaultID.bytes)
    }

    static func phraseAAD(vaultID: VaultID, profileID: UInt16, salt: Data) -> Data {
        var w = ByteWriter()
        w.append(phraseInfo); w.append(vaultID.bytes); w.appendUInt16(profileID); w.append(salt)
        return w.data
    }

    static func keyWrapAAD(header: Data, biometryHash: Data) -> Data {
        var w = ByteWriter()
        w.append(keyWrapInfo); w.append(header); w.appendUInt8(UInt8(biometryHash.count)); w.append(biometryHash)
        return w.data
    }

    static func sealKeyWrap(vrk: SymmetricKey, rebindKey: Data, header: Data, biometryHash: Data) throws -> SealedParts {
        try AEAD.seal(vrk.rawData(), key: SymmetricKey(data: rebindKey),
                      aad: keyWrapAAD(header: header, biometryHash: biometryHash))
    }

    static func openKeyWrap(_ wrap: SealedParts, rebindKey: Data, header: Data, biometryHash: Data) throws -> Data {
        do {
            let k = try AEAD.open(wrap, key: SymmetricKey(data: rebindKey),
                                  aad: keyWrapAAD(header: header, biometryHash: biometryHash))
            guard k.count == keyLength else { throw VaultError.integrityFailure("re-link vault key length") }
            return k
        } catch {
            throw VaultError.integrityFailure("re-link section failed authentication")
        }
    }

    static func normalised(_ hash: Data?) -> Data {
        guard let hash, hash.count == biometryHashLength else { return Data() }
        return hash
    }

    // MARK: Encoding (fixed layout, see SV-LOCAL-1 §8)

    /// Bytes written after the header. `keyWrap` is supplied by the writer.
    func encode(keyWrap: SealedParts) -> Data {
        var w = ByteWriter()
        w.appendUInt16(profileID)
        w.append(salt)
        w.append(phraseWrap.nonce); w.append(phraseWrap.ciphertext); w.append(phraseWrap.tag)
        w.appendUInt8(UInt8(biometryHash.count)); w.append(biometryHash)
        w.append(keyWrap.nonce); w.append(keyWrap.ciphertext); w.append(keyWrap.tag)
        return w.data
    }

    static func parse(_ r: inout ByteReader) throws -> (RebindSection, keyWrap: SealedParts) {
        func sealed32() throws -> SealedParts {
            SealedParts(nonce: try r.readData(AEAD.nonceLength), ciphertext: try r.readData(keyLength),
                        tag: try r.readData(AEAD.tagLength))
        }
        let profile = try r.readUInt16()
        let salt = try r.readData(saltLength)
        let phraseWrap = try sealed32()
        let bioLen = Int(try r.readUInt8())
        guard bioLen == 0 || bioLen == biometryHashLength else { throw VaultError.malformedInput("re-link section") }
        let bio = try r.readData(bioLen)
        let keyWrap = try sealed32()
        return (RebindSection(profileID: profile, salt: salt, phraseWrap: phraseWrap, biometryHash: bio), keyWrap)
    }
}
