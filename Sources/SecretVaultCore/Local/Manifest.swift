import Foundation

/// User-adjustable policy stored inside the encrypted manifest.
public struct VaultSettings: Equatable, Sendable {
    public static let idleTimeoutRange = 15...900
    public static let revealGraceRange = 0...300
    public static let clipboardClearRange = 10...120
    public static let trashRetentionDays = 30

    public var idleTimeoutSeconds = 60
    public var revealGraceSeconds = 30
    /// macOS: copying is off until explicitly enabled (Universal Clipboard can transfer copies).
    public var macClipboardEnabled = false
    public var clipboardClearSeconds = 30

    public init() {}

    public func validate() throws {
        guard Self.idleTimeoutRange.contains(idleTimeoutSeconds) else {
            throw VaultError.validationFailed(field: "Idle timeout", reason: "15–900 seconds")
        }
        guard Self.revealGraceRange.contains(revealGraceSeconds) else {
            throw VaultError.validationFailed(field: "Reveal grace", reason: "0–300 seconds")
        }
        guard Self.clipboardClearRange.contains(clipboardClearSeconds) else {
            throw VaultError.validationFailed(field: "Clipboard clearing", reason: "10–120 seconds")
        }
    }
}

public struct ManifestEntry: Equatable, Sendable {
    public let id: RecordID
    public let digest: Data   // SHA-256(recordID || nonce || ciphertext || tag)
}

public struct AuditEvent: Equatable, Sendable {
    public let at: Int64
    public let type: String   // e.g. "unlock", "export", "import", "purge". Never contains secrets.

    public init(at: Int64, type: String) {
        self.at = at
        self.type = type
    }
}

public struct ExportMarker: Equatable, Sendable {
    public let revision: UInt64
    public let at: Int64
}

/// Encrypted, authenticated vault inventory and state.
public struct Manifest: Equatable, Sendable {
    public static let version: UInt64 = 1
    public static let maxEvents = 200

    public var revision: UInt64
    public var createdAt: Int64
    public var entries: [ManifestEntry]          // sorted by id
    public var phraseVerifierKey: Data           // 32 random bytes; survives key rotation
    public var phraseVerifier: Data              // HMAC-SHA-256(phraseVerifierKey, canonical phrase)
    public var lastExport: ExportMarker?
    public var lastVerifiedDrillAt: Int64?
    public var settings: VaultSettings
    public var events: [AuditEvent]
    /// Random key for the fingerprint-change re-link section (ADR-021); nil when that's off.
    public var rebindKey: Data? = nil

    public mutating func log(_ type: String, at: Int64 = Clock.nowMillis()) {
        events.append(AuditEvent(at: at, type: type))
        if events.count > Self.maxEvents { events.removeFirst(events.count - Self.maxEvents) }
    }

    /// True when the vault has changed since the last completed export.
    public var hasUnbackedChanges: Bool {
        guard let e = lastExport else { return true }
        return e.revision != revision
    }

    func encode() -> Data {
        var m: [String: CBOR] = [
            "v": .unsigned(Self.version),
            "revision": .unsigned(revision),
            "created": .int(createdAt),
            "records": .array(entries.map { .map(["id": .bytes($0.id.bytes), "digest": .bytes($0.digest)]) }),
            "phraseVerifierKey": .bytes(phraseVerifierKey),
            "phraseVerifier": .bytes(phraseVerifier),
            "settings": .map([
                "idleTimeout": .unsigned(UInt64(settings.idleTimeoutSeconds)),
                "revealGrace": .unsigned(UInt64(settings.revealGraceSeconds)),
                "macClipboard": .bool(settings.macClipboardEnabled),
                "clipboardClear": .unsigned(UInt64(settings.clipboardClearSeconds)),
            ]),
            "events": .array(events.map { .map(["at": .int($0.at), "type": .text($0.type)]) }),
        ]
        if let e = lastExport { m["lastExport"] = .map(["revision": .unsigned(e.revision), "at": .int(e.at)]) }
        if let d = lastVerifiedDrillAt { m["lastDrill"] = .int(d) }
        if let k = rebindKey { m["rebindKey"] = .bytes(k) }
        return CBOREncoder.encode(.map(m))
    }

    static func decode(_ data: Data) throws -> Manifest {
        var limits = CBORLimits()
        limits.maxContainerItems = 25_000
        var f = try CBORFields(CBORDecoder.decode(data, limits: limits), ctx: "manifest")
        let v = try f.required("v").asUInt("manifest.v")
        guard v == version else { throw VaultError.unsupportedVersion("manifest \(v)") }
        let entries = try f.required("records").asArray("manifest.records").map { item -> ManifestEntry in
            var e = try CBORFields(item, ctx: "manifest.record")
            let entry = ManifestEntry(id: try RecordID(bytes: e.required("id").asBytes("id")),
                                      digest: try e.required("digest").asBytes("digest"))
            try e.finish()
            guard entry.digest.count == 32 else { throw VaultError.malformedInput("digest length") }
            return entry
        }
        var s = try CBORFields(f.required("settings"), ctx: "settings")
        var settings = VaultSettings()
        settings.idleTimeoutSeconds = Int(try s.required("idleTimeout").asUInt("idleTimeout"))
        settings.revealGraceSeconds = Int(try s.required("revealGrace").asUInt("revealGrace"))
        settings.macClipboardEnabled = try s.required("macClipboard").asBool("macClipboard")
        settings.clipboardClearSeconds = Int(try s.required("clipboardClear").asUInt("clipboardClear"))
        try s.finish()
        try settings.validate()

        let events = try f.required("events").asArray("events").map { item -> AuditEvent in
            var e = try CBORFields(item, ctx: "event")
            let ev = AuditEvent(at: try e.required("at").asInt64("at"), type: try e.required("type").asText("type"))
            try e.finish()
            return ev
        }
        var lastExport: ExportMarker?
        if let le = f.optional("lastExport") {
            var e = try CBORFields(le, ctx: "lastExport")
            lastExport = ExportMarker(revision: try e.required("revision").asUInt("revision"),
                                      at: try e.required("at").asInt64("at"))
            try e.finish()
        }
        let m = Manifest(
            revision: try f.required("revision").asUInt("revision"),
            createdAt: try f.required("created").asInt64("created"),
            entries: entries,
            phraseVerifierKey: try f.required("phraseVerifierKey").asBytes("phraseVerifierKey"),
            phraseVerifier: try f.required("phraseVerifier").asBytes("phraseVerifier"),
            lastExport: lastExport,
            lastVerifiedDrillAt: try f.optional("lastDrill").map { try $0.asInt64("lastDrill") },
            settings: settings,
            events: events,
            rebindKey: try f.optional("rebindKey").map { try $0.asBytes("rebindKey") })
        try f.finish()
        if let k = m.rebindKey, k.count != RebindSection.keyLength { throw VaultError.malformedInput("re-link key length") }
        guard m.phraseVerifier.count == 32, m.phraseVerifierKey.count == 32 else { throw VaultError.malformedInput("phrase verifier length") }
        for (a, b) in zip(m.entries, m.entries.dropFirst()) where !(a.id < b.id) {
            throw VaultError.integrityFailure("manifest records not strictly ordered")
        }
        return m
    }
}
