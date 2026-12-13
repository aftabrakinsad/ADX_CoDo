import Foundation

/// 128-bit random opaque identifier.
public struct RecordID: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let bytes: Data

    public init(bytes: Data) throws {
        guard bytes.count == 16 else { throw VaultError.malformedInput("identifier must be 16 bytes") }
        self.bytes = bytes
    }

    public static func random() throws -> RecordID { try RecordID(bytes: SecureRandom.bytes(16)) }

    public static func < (a: RecordID, b: RecordID) -> Bool { a.bytes.lexicographicallyPrecedes(b.bytes) }

    public var description: String { Bytes.hex(bytes) }
}

public typealias VaultID = RecordID

public enum SecretKind: String, CaseIterable, Sendable, Identifiable {
    case password
    case apiKey = "api_key"
    case recoveryCodes = "recovery_codes"
    case sshPrivateKey = "ssh_private_key"
    case secureNote = "secure_note"
    case totp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .password: return "Password"
        case .apiKey: return "API Key / Token"
        case .recoveryCodes: return "Recovery Codes"
        case .sshPrivateKey: return "SSH Private Key"
        case .secureNote: return "Secure Note"
        case .totp: return "Authenticator (TOTP)"
        }
    }

    /// Compact name for navigation titles on narrow screens.
    public var shortName: String {
        switch self {
        case .password: return "Password"
        case .apiKey: return "API Key"
        case .recoveryCodes: return "Recovery Codes"
        case .sshPrivateKey: return "SSH Key"
        case .secureNote: return "Note"
        case .totp: return "2FA Code"
        }
    }

    public var systemImage: String {
        switch self {
        case .password: return "key.fill"
        case .apiKey: return "chevron.left.forwardslash.chevron.right"
        case .recoveryCodes: return "list.number"
        case .sshPrivateKey: return "terminal.fill"
        case .secureNote: return "note.text"
        case .totp: return "clock.badge.checkmark"
        }
    }
}

public struct RecoveryCode: Equatable, Sendable, Identifiable {
    public var id: RecordID
    public var value: String
    public var used: Bool

    public init(id: RecordID, value: String, used: Bool = false) {
        self.id = id
        self.value = value
        self.used = used
    }
}

public struct CustomField: Equatable, Sendable, Identifiable {
    public var id: RecordID
    public var label: String
    public var value: String
    public var concealed: Bool

    public init(id: RecordID, label: String, value: String, concealed: Bool) {
        self.id = id
        self.label = label
        self.value = value
        self.concealed = concealed
    }
}

/// Type-specific secret content. Secret values are stored exactly as entered:
/// no trimming, case folding or Unicode normalisation.
public enum SecretPayload: Equatable, Sendable {
    case password(username: String, password: String, website: String)
    case apiKey(provider: String, key: String, environment: String)
    case recoveryCodes(codes: [RecoveryCode])
    case sshPrivateKey(keyText: String, publicKey: String)
    case secureNote(content: String)
    case totp(TOTPParameters, issuer: String, account: String)

    public var kind: SecretKind {
        switch self {
        case .password: return .password
        case .apiKey: return .apiKey
        case .recoveryCodes: return .recoveryCodes
        case .sshPrivateKey: return .sshPrivateKey
        case .secureNote: return .secureNote
        case .totp: return .totp
        }
    }

    public static func empty(_ kind: SecretKind) -> SecretPayload {
        switch kind {
        case .password: return .password(username: "", password: "", website: "")
        case .apiKey: return .apiKey(provider: "", key: "", environment: "")
        case .recoveryCodes: return .recoveryCodes(codes: [])
        case .sshPrivateKey: return .sshPrivateKey(keyText: "", publicKey: "")
        case .secureNote: return .secureNote(content: "")
        case .totp: return .totp(TOTPParameters(secret: Data()), issuer: "", account: "")
        }
    }
}

public struct VaultRecord: Equatable, Sendable, Identifiable {
    public static let schemaVersion: UInt64 = 1

    public var id: RecordID
    public var title: String
    public var payload: SecretPayload
    public var notes: String
    public var tags: [String]
    public var customFields: [CustomField]
    public var createdAt: Int64          // Unix milliseconds
    public var updatedAt: Int64
    public var revision: UInt64          // increments on every saved change
    public var deletedAt: Int64?         // non-nil = in encrypted trash
    public var originVault: VaultID      // vault where the record was first created (provenance)

    public var kind: SecretKind { payload.kind }
    public var isTrashed: Bool { deletedAt != nil }

    public init(
        id: RecordID, title: String, payload: SecretPayload, notes: String = "", tags: [String] = [],
        customFields: [CustomField] = [], createdAt: Int64, updatedAt: Int64, revision: UInt64 = 1,
        deletedAt: Int64? = nil, originVault: VaultID
    ) {
        self.id = id
        self.title = title
        self.payload = payload
        self.notes = notes
        self.tags = tags
        self.customFields = customFields
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revision = revision
        self.deletedAt = deletedAt
        self.originVault = originVault
    }
}

public enum Clock {
    public static func nowMillis() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)) }
}
