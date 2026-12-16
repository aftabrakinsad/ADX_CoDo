import Foundation

/// Slows down repeated wrong recovery phrases on the fingerprint-change screen (ADR-021).
/// The first three attempts are free; after that each one waits 30 s, 60 s, 2 min, … up to 1 hour.
/// Stored as plain text ("<failures> <last attempt ms>") next to the vault — not secret. Anyone
/// who can edit the app's folder can reset it, so this is a nuisance layer only; the real
/// protection is the Argon2id cost of every guess.
struct RebindThrottle {
    let url: URL
    static let freeAttempts = 3
    static let baseDelaySeconds = 30
    static let maxDelaySeconds = 3_600

    func load() -> (failures: Int, lastAt: Int64) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return (0, 0) }
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard parts.count == 2, let f = Int(parts[0]), let t = Int64(parts[1]), f >= 0 else { return (0, 0) }
        return (f, t)
    }

    static func delaySeconds(afterFailures failures: Int) -> Int {
        guard failures >= freeAttempts else { return 0 }
        let exponent = min(failures - freeAttempts, 7)
        return min(maxDelaySeconds, baseDelaySeconds << exponent)
    }

    func checkAllowed(now: Int64) throws {
        let s = load()
        let wait = Self.delaySeconds(afterFailures: s.failures)
        guard wait > 0 else { return }
        let elapsed = max(0, (now - s.lastAt) / 1_000)
        if elapsed < Int64(wait) { throw VaultError.tryAgainLater(seconds: wait - Int(elapsed)) }
    }

    func recordFailure(now: Int64) {
        let s = load()
        try? Data("\(s.failures + 1) \(now)".utf8).write(to: url, options: .atomic)
    }

    func reset() { try? FileManager.default.removeItem(at: url) }
}
