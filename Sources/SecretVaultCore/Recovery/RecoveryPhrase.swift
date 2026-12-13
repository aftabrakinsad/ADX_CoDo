import Foundation

/// Six words drawn uniformly at random from the 7,776-word EFF list (~77.5 bits).
///
/// The phrase is never stored. The vault keeps only an HMAC verifier (inside the encrypted
/// manifest) so it can tell you when a re-entered phrase does not belong to this vault.
public struct RecoveryPhrase: Equatable, Sendable {
    public static let wordCount = 6
    public let words: [String]

    /// Canonical form used as Argon2id input: lowercase words joined by single spaces.
    public var canonical: String { words.joined(separator: " ") }
    public var canonicalData: Data { Data(canonical.utf8) }

    /// Approximate entropy in bits.
    public static var entropyBits: Double { Double(wordCount) * log2(Double(Wordlist.words.count)) }

    public init(words: [String]) throws {
        guard words.count == Self.wordCount else {
            throw VaultError.invalidRecoveryPhrase("expected \(Self.wordCount) words, got \(words.count)")
        }
        for (i, w) in words.enumerated() where Wordlist.index[w] == nil {
            throw VaultError.invalidRecoveryPhrase("word \(i + 1) (\"\(w)\") is not in the word list")
        }
        self.words = words
    }

    /// Accepts any spacing, line breaks and letter case.
    public init(parsing text: String) throws {
        let words = text.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        try self.init(words: words)
    }

    public static func generate() throws -> RecoveryPhrase {
        let list = Wordlist.words
        var words: [String] = []
        for _ in 0..<wordCount {
            words.append(list[Int(try SecureRandom.uniform(below: UInt32(list.count)))])
        }
        return try RecoveryPhrase(words: words)
    }

    /// Positions (1-based) the user must re-type to confirm they wrote the phrase down.
    public static func verificationPositions(count: Int = 3) throws -> [Int] {
        var positions = Set<Int>()
        while positions.count < count {
            positions.insert(Int(try SecureRandom.uniform(below: UInt32(wordCount))) + 1)
        }
        return positions.sorted()
    }
}

public enum Wordlist {
    public static let words: [String] = {
        let text = EFFWordlist.text
        let digest = Bytes.hex(KDF.sha256(Data(text.utf8)))
        precondition(digest == EFFWordlist.sha256Hex, "Recovery word list is corrupted")
        let list = text.split(separator: "\n").map(String.init)
        precondition(list.count == 7_776 && Set(list).count == 7_776, "Recovery word list is corrupted")
        return list
    }()

    static let index: [String: Int] = {
        var d: [String: Int] = [:]
        for (i, w) in words.enumerated() { d[w] = i }
        return d
    }()

    /// Words starting with `prefix`, for typing assistance.
    public static func completions(for prefix: String, limit: Int = 8) -> [String] {
        let p = prefix.lowercased()
        guard !p.isEmpty else { return [] }
        return Array(words.lazy.filter { $0.hasPrefix(p) }.prefix(limit))
    }

    public static func contains(_ word: String) -> Bool { index[word.lowercased()] != nil }
}
