import CryptoKit
import Foundation

// MARK: - Base32 (RFC 4648)

public enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    /// Strict decoder. Accepts upper or lower case, ignores spaces and hyphens used
    /// for grouping, accepts optional '=' padding only at the end and only of a valid length.
    public static func decode(_ input: String) throws -> Data {
        var chars: [UInt8] = []
        for c in input.utf8 where c != 0x20 && c != 0x2D { chars.append(c) }
        while chars.last == UInt8(ascii: "=") { chars.removeLast() }
        let padCount = input.utf8.filter { $0 == UInt8(ascii: "=") }.count
        if padCount > 0 {
            let total = chars.count + padCount
            guard total % 8 == 0, [1, 3, 4, 6].contains(padCount) else {
                throw VaultError.validationFailed(field: "Secret", reason: "invalid Base32 padding")
            }
        }
        guard !chars.isEmpty else { throw VaultError.validationFailed(field: "Secret", reason: "empty") }
        // Valid unpadded lengths mod 8 are 0, 2, 4, 5, 7.
        guard [0, 2, 4, 5, 7].contains(chars.count % 8) else {
            throw VaultError.validationFailed(field: "Secret", reason: "invalid Base32 length")
        }
        var buffer: UInt64 = 0
        var bits = 0
        var out = Data()
        for c in chars {
            let upper = (c >= 97 && c <= 122) ? c - 32 : c
            guard let v = alphabet.firstIndex(of: upper) else {
                throw VaultError.validationFailed(field: "Secret", reason: "contains characters that are not Base32")
            }
            buffer = (buffer << 5) | UInt64(v)
            bits += 5
            if bits >= 8 {
                bits -= 8
                out.append(UInt8(truncatingIfNeeded: buffer >> UInt64(bits)))
            }
        }
        // Leftover bits must be zero (canonical encoding).
        if bits > 0, buffer & ((1 << UInt64(bits)) - 1) != 0 {
            throw VaultError.validationFailed(field: "Secret", reason: "non-canonical Base32 ending")
        }
        return out
    }

    public static func encode(_ data: Data) -> String {
        var out: [UInt8] = []
        var buffer: UInt64 = 0
        var bits = 0
        for b in data {
            buffer = (buffer << 8) | UInt64(b)
            bits += 8
            while bits >= 5 {
                bits -= 5
                out.append(alphabet[Int((buffer >> UInt64(bits)) & 31)])
            }
        }
        if bits > 0 { out.append(alphabet[Int((buffer << UInt64(5 - bits)) & 31)]) }
        return String(decoding: out, as: UTF8.self)
    }
}

// MARK: - TOTP (RFC 6238)

public enum TOTPAlgorithm: String, CaseIterable, Sendable, Codable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
}

public struct TOTPParameters: Equatable, Sendable {
    public static let allowedDigits = 6...8
    public static let allowedPeriods: ClosedRange<Int> = 10...300
    public static let allowedSecretBytes = 10...256

    public var secret: Data
    public var algorithm: TOTPAlgorithm
    public var digits: Int
    public var period: Int

    public init(secret: Data, algorithm: TOTPAlgorithm = .sha1, digits: Int = 6, period: Int = 30) {
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
    }

    public func validate() throws {
        guard Self.allowedSecretBytes.contains(secret.count) else {
            throw VaultError.validationFailed(field: "Secret", reason: "must decode to 10–256 bytes")
        }
        guard Self.allowedDigits.contains(digits) else {
            throw VaultError.validationFailed(field: "Digits", reason: "must be 6, 7 or 8")
        }
        guard Self.allowedPeriods.contains(period) else {
            throw VaultError.validationFailed(field: "Period", reason: "must be 10–300 seconds")
        }
    }
}

public enum TOTP {
    /// Code for Unix time `unixTime` (seconds). Times before 1970 are rejected.
    public static func code(_ p: TOTPParameters, unixTime: Int64) throws -> String {
        try p.validate()
        guard unixTime >= 0 else { throw VaultError.validationFailed(field: "Clock", reason: "time before 1970") }
        let counter = UInt64(unixTime) / UInt64(p.period)
        return hotp(p, counter: counter)
    }

    /// Seconds left in the current period.
    public static func secondsRemaining(period: Int, unixTime: Int64) -> Int {
        period - Int(unixTime % Int64(period))
    }

    static func hotp(_ p: TOTPParameters, counter: UInt64) -> String {
        var msg = Data(count: 8)
        for i in 0..<8 { msg[i] = UInt8(truncatingIfNeeded: counter >> UInt64(56 - 8 * i)) }
        let key = SymmetricKey(data: p.secret)
        let mac: [UInt8]
        switch p.algorithm {
        case .sha1: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: msg, using: key))
        case .sha256: mac = Array(HMAC<SHA256>.authenticationCode(for: msg, using: key))
        case .sha512: mac = Array(HMAC<SHA512>.authenticationCode(for: msg, using: key))
        }
        let offset = Int(mac[mac.count - 1] & 0x0F)
        let binary = (UInt32(mac[offset] & 0x7F) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        var modulus: UInt32 = 1
        for _ in 0..<p.digits { modulus *= 10 }
        let value = binary % modulus
        let s = String(value)
        return String(repeating: "0", count: p.digits - s.count) + s
    }

    /// Parses an `otpauth://totp/...` URI as shown in setup QR codes.
    public static func parseURI(_ uri: String) throws -> (params: TOTPParameters, issuer: String?, account: String?) {
        guard let comps = URLComponents(string: uri.trimmingCharacters(in: .whitespacesAndNewlines)),
              comps.scheme?.lowercased() == "otpauth",
              comps.host?.lowercased() == "totp"
        else { throw VaultError.validationFailed(field: "URI", reason: "not an otpauth://totp URI") }

        var query: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            let key = item.name.lowercased()
            guard query[key] == nil else {
                throw VaultError.validationFailed(field: "URI", reason: "duplicate parameter '\(item.name)'")
            }
            query[key] = item.value ?? ""
        }
        guard let secretText = query["secret"] else {
            throw VaultError.validationFailed(field: "URI", reason: "missing secret")
        }
        var params = TOTPParameters(secret: try Base32.decode(secretText))
        if let a = query["algorithm"] {
            guard let alg = TOTPAlgorithm(rawValue: a.uppercased()) else {
                throw VaultError.validationFailed(field: "URI", reason: "unknown algorithm")
            }
            params.algorithm = alg
        }
        if let d = query["digits"] {
            guard let n = Int(d) else { throw VaultError.validationFailed(field: "URI", reason: "digits") }
            params.digits = n
        }
        if let p = query["period"] {
            guard let n = Int(p) else { throw VaultError.validationFailed(field: "URI", reason: "period") }
            params.period = n
        }
        try params.validate()

        let label = comps.path.hasPrefix("/") ? String(comps.path.dropFirst()) : comps.path
        var issuer = query["issuer"]
        var account: String? = label.isEmpty ? nil : label
        if let colon = label.firstIndex(of: ":") {
            let labelIssuer = String(label[..<colon])
            account = String(label[label.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if issuer == nil { issuer = labelIssuer }
        }
        return (params, issuer, account)
    }
}
