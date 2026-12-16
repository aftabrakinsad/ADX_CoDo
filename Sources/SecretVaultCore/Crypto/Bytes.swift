import Foundation

/// Big-endian binary writer used for every on-disk header.
public struct ByteWriter {
    public private(set) var data = Data()
    public init() {}

    public mutating func append(_ bytes: Data) { data.append(bytes) }
    public mutating func append(_ bytes: [UInt8]) { data.append(contentsOf: bytes) }
    public mutating func appendASCII(_ s: String) { data.append(contentsOf: Array(s.utf8)) }

    public mutating func appendUInt8(_ v: UInt8) { data.append(v) }

    public mutating func appendUInt16(_ v: UInt16) {
        data.append(UInt8(truncatingIfNeeded: v >> 8))
        data.append(UInt8(truncatingIfNeeded: v))
    }

    public mutating func appendUInt32(_ v: UInt32) {
        for shift in stride(from: 24, through: 0, by: -8) {
            data.append(UInt8(truncatingIfNeeded: v >> UInt32(shift)))
        }
    }

    public mutating func appendUInt64(_ v: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            data.append(UInt8(truncatingIfNeeded: v >> UInt64(shift)))
        }
    }
}

/// Bounds-checked big-endian reader for untrusted input. Never traps on short input.
public struct ByteReader {
    private let bytes: [UInt8]
    public private(set) var offset = 0

    public init(_ data: Data) { self.bytes = Array(data) }

    public var remaining: Int { bytes.count - offset }
    public var isAtEnd: Bool { offset == bytes.count }

    public mutating func read(_ count: Int) throws -> [UInt8] {
        guard count >= 0, count <= remaining else {
            throw VaultError.malformedInput("unexpected end of data")
        }
        let slice = Array(bytes[offset..<(offset + count)])
        offset += count
        return slice
    }

    public mutating func readData(_ count: Int) throws -> Data { Data(try read(count)) }

    public mutating func readUInt8() throws -> UInt8 { try read(1)[0] }

    public mutating func readUInt16() throws -> UInt16 {
        let b = try read(2)
        return UInt16(b[0]) << 8 | UInt16(b[1])
    }

    public mutating func readUInt32() throws -> UInt32 {
        let b = try read(4)
        return b.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }

    public mutating func readUInt64() throws -> UInt64 {
        let b = try read(8)
        return b.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    }
}

public enum Bytes {
    /// Constant-time comparison (length is not secret).
    public static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for (x, y) in zip(a, b) { diff |= x ^ y }
        return diff == 0
    }

    public static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public static func fromHex(_ hex: String) -> Data? {
        let chars = Array(hex.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var out = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            out.append(hi << 4 | lo)
            i += 2
        }
        return out
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: return c - 48
        case 97...102: return c - 87
        case 65...70: return c - 55
        default: return nil
        }
    }

    /// Best-effort overwrite. Swift and Foundation may hold other copies; see docs/security/residual-risks.md.
    public static func wipe(_ data: inout Data) {
        data.resetBytes(in: data.startIndex..<data.endIndex)
    }

    public static func wipe(_ bytes: inout [UInt8]) {
        for i in bytes.indices { bytes[i] = 0 }
    }
}
