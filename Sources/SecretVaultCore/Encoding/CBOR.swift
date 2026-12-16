import Foundation

/// Restricted, deterministic CBOR (RFC 8949 §4.2.1 "core deterministic encoding").
///
/// Supported: unsigned and negative integers, byte strings, UTF-8 text strings,
/// arrays, maps with text keys, false/true/null. Everything else — floats, tags,
/// indefinite lengths, non-shortest integers, unsorted or duplicate map keys,
/// invalid UTF-8, trailing bytes — is rejected by the decoder.
public indirect enum CBOR: Equatable, Sendable {
    case unsigned(UInt64)
    case negative(UInt64)        // value is -1 - n
    case bytes(Data)
    case text(String)
    case array([CBOR])
    case map([String: CBOR])
    case bool(Bool)
    case null

    public static func int(_ v: Int64) -> CBOR {
        v >= 0 ? .unsigned(UInt64(v)) : .negative(UInt64(-1 - v))
    }
}

public struct CBORLimits: Sendable {
    public var maxDepth = 16
    public var maxContainerItems = 50_000
    public var maxStringBytes = 1 << 20      // 1 MiB per string
    public init() {}
}

// MARK: - Encoding

public enum CBOREncoder {
    public static func encode(_ value: CBOR) -> Data {
        var out = Data()
        write(value, into: &out)
        return out
    }

    private static func head(_ major: UInt8, _ n: UInt64, into out: inout Data) {
        let m = major << 5
        switch n {
        case 0..<24: out.append(m | UInt8(n))
        case 24...0xFF: out.append(m | 24); out.append(UInt8(n))
        case 0x100...0xFFFF:
            out.append(m | 25)
            out.append(UInt8(n >> 8)); out.append(UInt8(truncatingIfNeeded: n))
        case 0x1_0000...0xFFFF_FFFF:
            out.append(m | 26)
            for s in stride(from: 24, through: 0, by: -8) { out.append(UInt8(truncatingIfNeeded: n >> UInt64(s))) }
        default:
            out.append(m | 27)
            for s in stride(from: 56, through: 0, by: -8) { out.append(UInt8(truncatingIfNeeded: n >> UInt64(s))) }
        }
    }

    private static func write(_ v: CBOR, into out: inout Data) {
        switch v {
        case .unsigned(let n): head(0, n, into: &out)
        case .negative(let n): head(1, n, into: &out)
        case .bytes(let d): head(2, UInt64(d.count), into: &out); out.append(d)
        case .text(let s):
            let u = Data(s.utf8)
            head(3, UInt64(u.count), into: &out); out.append(u)
        case .array(let items):
            head(4, UInt64(items.count), into: &out)
            for i in items { write(i, into: &out) }
        case .map(let dict):
            head(5, UInt64(dict.count), into: &out)
            let entries = dict.map { (key: encode(.text($0.key)), value: $0.value) }
                .sorted { $0.key.lexicographicallyPrecedes($1.key) }
            for e in entries { out.append(e.key); write(e.value, into: &out) }
        case .bool(let b): out.append(b ? 0xF5 : 0xF4)
        case .null: out.append(0xF6)
        }
    }
}

// MARK: - Strict decoding

public struct CBORDecoder {
    private let bytes: [UInt8]
    private var pos = 0
    private let limits: CBORLimits

    public static func decode(_ data: Data, limits: CBORLimits = CBORLimits()) throws -> CBOR {
        var d = CBORDecoder(bytes: Array(data), limits: limits)
        let v = try d.item(depth: 0)
        guard d.pos == d.bytes.count else { throw VaultError.malformedInput("trailing bytes after CBOR item") }
        return v
    }

    private init(bytes: [UInt8], limits: CBORLimits) {
        self.bytes = bytes
        self.limits = limits
    }

    private mutating func byte() throws -> UInt8 {
        guard pos < bytes.count else { throw VaultError.malformedInput("truncated CBOR") }
        defer { pos += 1 }
        return bytes[pos]
    }

    private mutating func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, n <= bytes.count - pos else { throw VaultError.malformedInput("truncated CBOR") }
        defer { pos += n }
        return Array(bytes[pos..<(pos + n)])
    }

    /// Reads an argument and enforces the shortest-form rule.
    private mutating func argument(_ info: UInt8) throws -> UInt64 {
        switch info {
        case 0..<24: return UInt64(info)
        case 24:
            let v = UInt64(try byte())
            guard v >= 24 else { throw VaultError.malformedInput("non-shortest CBOR integer") }
            return v
        case 25:
            let v = try take(2).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard v > 0xFF else { throw VaultError.malformedInput("non-shortest CBOR integer") }
            return v
        case 26:
            let v = try take(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard v > 0xFFFF else { throw VaultError.malformedInput("non-shortest CBOR integer") }
            return v
        case 27:
            let v = try take(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard v > 0xFFFF_FFFF else { throw VaultError.malformedInput("non-shortest CBOR integer") }
            return v
        default:
            throw VaultError.malformedInput("indefinite-length or reserved CBOR encoding")
        }
    }

    private mutating func length(_ info: UInt8, max: Int) throws -> Int {
        let n = try argument(info)
        guard n <= UInt64(max) else { throw VaultError.resourceLimitExceeded("CBOR length \(n)") }
        // Every string byte and every container item needs at least one input byte.
        guard n <= UInt64(bytes.count - pos) else { throw VaultError.malformedInput("truncated CBOR") }
        return Int(n)
    }

    private mutating func item(depth: Int) throws -> CBOR {
        guard depth <= limits.maxDepth else { throw VaultError.resourceLimitExceeded("CBOR nesting depth") }
        let initial = try byte()
        let major = initial >> 5
        let info = initial & 0x1F
        switch major {
        case 0: return .unsigned(try argument(info))
        case 1: return .negative(try argument(info))
        case 2:
            let n = try length(info, max: limits.maxStringBytes)
            return .bytes(Data(try take(n)))
        case 3:
            let n = try length(info, max: limits.maxStringBytes)
            let raw = Data(try take(n))
            // String(decoding:) repairs invalid sequences; a repaired string no longer
            // round-trips to the same bytes, so the comparison rejects invalid UTF-8
            // while keeping every valid byte (including a leading U+FEFF) intact.
            let s = String(decoding: raw, as: UTF8.self)
            guard Data(s.utf8) == raw else {
                throw VaultError.malformedInput("invalid UTF-8 text")
            }
            return .text(s)
        case 4:
            let n = try length(info, max: limits.maxContainerItems)
            var items: [CBOR] = []
            items.reserveCapacity(Swift.min(n, 1024))
            for _ in 0..<n { items.append(try item(depth: depth + 1)) }
            return .array(items)
        case 5:
            let n = try length(info, max: limits.maxContainerItems)
            var dict: [String: CBOR] = [:]
            var previousKey: [UInt8]? = nil
            for _ in 0..<n {
                let keyStart = pos
                guard case .text(let key) = try item(depth: depth + 1) else {
                    throw VaultError.malformedInput("CBOR map keys must be text")
                }
                let keyBytes = Array(bytes[keyStart..<pos])
                if let prev = previousKey, !prev.lexicographicallyPrecedes(keyBytes) {
                    throw VaultError.malformedInput("CBOR map keys duplicated or not in canonical order")
                }
                previousKey = keyBytes
                dict[key] = try item(depth: depth + 1)
            }
            return .map(dict)
        case 7:
            switch info {
            case 20: return .bool(false)
            case 21: return .bool(true)
            case 22: return .null
            default: throw VaultError.malformedInput("unsupported CBOR simple value or float")
            }
        default:
            throw VaultError.malformedInput("CBOR tags are not allowed")
        }
    }
}

// MARK: - Typed access helpers for schema decoding

public extension CBOR {
    func asMap(_ ctx: String) throws -> [String: CBOR] {
        guard case .map(let m) = self else { throw VaultError.malformedInput("\(ctx): expected map") }
        return m
    }
    func asArray(_ ctx: String) throws -> [CBOR] {
        guard case .array(let a) = self else { throw VaultError.malformedInput("\(ctx): expected array") }
        return a
    }
    func asText(_ ctx: String) throws -> String {
        guard case .text(let s) = self else { throw VaultError.malformedInput("\(ctx): expected text") }
        return s
    }
    func asBytes(_ ctx: String) throws -> Data {
        guard case .bytes(let b) = self else { throw VaultError.malformedInput("\(ctx): expected bytes") }
        return b
    }
    func asBool(_ ctx: String) throws -> Bool {
        guard case .bool(let b) = self else { throw VaultError.malformedInput("\(ctx): expected bool") }
        return b
    }
    func asUInt(_ ctx: String) throws -> UInt64 {
        guard case .unsigned(let n) = self else { throw VaultError.malformedInput("\(ctx): expected unsigned integer") }
        return n
    }
    func asInt64(_ ctx: String) throws -> Int64 {
        switch self {
        case .unsigned(let n) where n <= UInt64(Int64.max): return Int64(n)
        case .negative(let n) where n < UInt64(Int64.max): return -1 - Int64(n)
        default: throw VaultError.malformedInput("\(ctx): expected 64-bit integer")
        }
    }
}

/// Reads fields from a decoded map and rejects unknown keys.
public struct CBORFields {
    private let map: [String: CBOR]
    private let ctx: String
    private var used = Set<String>()

    public init(_ value: CBOR, ctx: String) throws {
        self.map = try value.asMap(ctx)
        self.ctx = ctx
    }

    public mutating func required(_ key: String) throws -> CBOR {
        guard let v = map[key] else { throw VaultError.malformedInput("\(ctx): missing '\(key)'") }
        used.insert(key)
        return v
    }

    public mutating func optional(_ key: String) -> CBOR? {
        guard let v = map[key] else { return nil }
        used.insert(key)
        return v
    }

    /// Call after reading every field. Unknown fields mean a newer or tampered format.
    public func finish() throws {
        let unknown = Set(map.keys).subtracting(used)
        guard unknown.isEmpty else {
            throw VaultError.malformedInput("\(ctx): unknown field(s) \(unknown.sorted().joined(separator: ", "))")
        }
    }
}
