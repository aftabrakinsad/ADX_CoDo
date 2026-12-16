import CArgon2
import CryptoKit
import Foundation
import Security

// MARK: - Randomness

/// All randomness comes from the system CSPRNG via SecRandomCopyBytes.
public enum SecureRandom {
    public static func bytes(_ count: Int) throws -> Data {
        var out = Data(count: count)
        let status = out.withUnsafeMutableBytes { buf -> Int32 in
            guard let base = buf.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else { throw VaultError.randomGenerationFailed }
        return out
    }

    /// Uniform integer in 0..<upperBound by rejection sampling (no modulo bias).
    public static func uniform(below upperBound: UInt32) throws -> UInt32 {
        precondition(upperBound > 0)
        let limit = UInt32.max - (UInt32.max % upperBound)  // largest multiple of upperBound
        while true {
            let b = try bytes(4)
            let v = b.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            if v < limit { return v % upperBound }
        }
    }
}

// MARK: - Authenticated encryption (AES-256-GCM)

public struct SealedParts: Equatable, Sendable {
    public let nonce: Data       // 12 bytes
    public let ciphertext: Data
    public let tag: Data         // 16 bytes

    public init(nonce: Data, ciphertext: Data, tag: Data) {
        self.nonce = nonce
        self.ciphertext = ciphertext
        self.tag = tag
    }
}

public enum AEAD {
    public static let keyLength = 32
    public static let nonceLength = 12
    public static let tagLength = 16

    /// Encrypts with a fresh random nonce unless one is injected (test vectors only).
    public static func seal(_ plaintext: Data, key: SymmetricKey, aad: Data, nonce: Data? = nil) throws -> SealedParts {
        guard key.bitCount == 256 else { throw VaultError.unsafeParameters("AES key must be 256 bits") }
        let nonceBytes = try nonce ?? SecureRandom.bytes(nonceLength)
        guard nonceBytes.count == nonceLength else { throw VaultError.unsafeParameters("nonce length") }
        do {
            let box = try AES.GCM.seal(plaintext, using: key, nonce: AES.GCM.Nonce(data: nonceBytes), authenticating: aad)
            // CryptoKit returns slices of a combined buffer (non-zero startIndex); copy so
            // callers can index from 0 safely.
            return SealedParts(nonce: Data(nonceBytes), ciphertext: Data(box.ciphertext), tag: Data(box.tag))
        } catch {
            throw VaultError.keyDerivationFailed("AES-GCM seal failed")
        }
    }

    /// Verifies the tag before returning any plaintext. Any failure is reported as `.authenticationFailed`.
    public static func open(_ parts: SealedParts, key: SymmetricKey, aad: Data) throws -> Data {
        guard key.bitCount == 256,
              parts.nonce.count == nonceLength,
              parts.tag.count == tagLength
        else { throw VaultError.authenticationFailed }
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: parts.nonce), ciphertext: parts.ciphertext, tag: parts.tag)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw VaultError.authenticationFailed
        }
    }
}

// MARK: - HKDF-SHA-256

public enum KDF {
    public static func hkdfSHA256(ikm: SymmetricKey, salt: Data, info: Data, length: Int = 32) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: salt, info: info, outputByteCount: length)
    }

    public static func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    public static func hmacSHA256(key: SymmetricKey, _ data: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }
}

extension SymmetricKey {
    /// Copies key bytes out. Use only where an API requires raw bytes (Keychain storage, HKDF tests).
    public func rawData() -> Data { withUnsafeBytes { Data($0) } }
}

// MARK: - Argon2id

public struct Argon2Parameters: Equatable, Sendable {
    public let memoryKiB: UInt32
    public let iterations: UInt32
    public let lanes: UInt32
    public let outputLength: Int

    public init(memoryKiB: UInt32, iterations: UInt32, lanes: UInt32, outputLength: Int) {
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.lanes = lanes
        self.outputLength = outputLength
    }
}

public enum Argon2id {
    /// Argon2id version 0x13 (RFC 9106) using the vendored reference implementation.
    public static func derive(
        password: Data,
        salt: Data,
        parameters p: Argon2Parameters,
        secret: Data = Data(),
        associatedData: Data = Data()
    ) throws -> Data {
        guard salt.count >= 8, p.outputLength >= 4, p.lanes >= 1, p.iterations >= 1,
              p.memoryKiB >= 8 * p.lanes
        else { throw VaultError.unsafeParameters("Argon2id parameters") }

        var out = [UInt8](repeating: 0, count: p.outputLength)
        var pwd = [UInt8](password)
        var saltBytes = [UInt8](salt)
        var sec = [UInt8](secret)
        var ad = [UInt8](associatedData)
        defer {
            Bytes.wipe(&pwd)
            Bytes.wipe(&sec)
        }

        let rc: Int32 = out.withUnsafeMutableBufferPointer { outP in
            pwd.withUnsafeMutableBufferPointer { pwdP in
                saltBytes.withUnsafeMutableBufferPointer { saltP in
                    sec.withUnsafeMutableBufferPointer { secP in
                        ad.withUnsafeMutableBufferPointer { adP in
                            var ctx = argon2_context()
                            ctx.out = outP.baseAddress
                            ctx.outlen = UInt32(outP.count)
                            ctx.pwd = pwdP.count > 0 ? pwdP.baseAddress : nil
                            ctx.pwdlen = UInt32(pwdP.count)
                            ctx.salt = saltP.baseAddress
                            ctx.saltlen = UInt32(saltP.count)
                            ctx.secret = secP.count > 0 ? secP.baseAddress : nil
                            ctx.secretlen = UInt32(secP.count)
                            ctx.ad = adP.count > 0 ? adP.baseAddress : nil
                            ctx.adlen = UInt32(adP.count)
                            ctx.t_cost = p.iterations
                            ctx.m_cost = p.memoryKiB
                            ctx.lanes = p.lanes
                            ctx.threads = 1
                            ctx.version = 0x13
                            ctx.allocate_cbk = nil
                            ctx.free_cbk = nil
                            ctx.flags = 0
                            return argon2_ctx(&ctx, Argon2_id)
                        }
                    }
                }
            }
        }
        guard rc == 0 else { throw VaultError.keyDerivationFailed("Argon2id error \(rc)") }
        let result = Data(out)
        Bytes.wipe(&out)
        return result
    }
}
