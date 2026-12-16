import Foundation

// MARK: - Validation

public enum RecordLimits {
    public static let maxEncodedRecordBytes = 1 << 20      // 1 MiB
    public static let maxTitleBytes = 1_024
    public static let maxShortFieldBytes = 2_048
    public static let maxSecretBytes = 64 * 1_024
    public static let maxSSHKeyBytes = 256 * 1_024
    public static let maxNoteBytes = 900 * 1_024
    public static let maxTags = 32
    public static let maxTagBytes = 64
    public static let maxCustomFields = 64
    public static let maxRecoveryCodes = 500
    public static let maxRecoveryCodeBytes = 1_024
}

public enum RecordValidator {
    /// Rejects invalid records. Never modifies values: what you enter is what is stored.
    public static func validate(_ r: VaultRecord) throws {
        try nonBlank(r.title, "Title")
        try maxBytes(r.title, RecordLimits.maxTitleBytes, "Title")
        try maxBytes(r.notes, RecordLimits.maxNoteBytes, "Notes")

        guard r.tags.count <= RecordLimits.maxTags else {
            throw VaultError.validationFailed(field: "Tags", reason: "at most \(RecordLimits.maxTags) tags")
        }
        var seenTags = Set<Data>()
        for t in r.tags {
            try nonBlank(t, "Tag")
            try maxBytes(t, RecordLimits.maxTagBytes, "Tag")
            guard !t.contains(where: \.isNewline) else {
                throw VaultError.validationFailed(field: "Tag", reason: "cannot contain line breaks")
            }
            guard seenTags.insert(Data(t.utf8)).inserted else {
                throw VaultError.validationFailed(field: "Tags", reason: "duplicate tag '\(t)'")
            }
        }

        guard r.customFields.count <= RecordLimits.maxCustomFields else {
            throw VaultError.validationFailed(field: "Custom fields", reason: "at most \(RecordLimits.maxCustomFields)")
        }
        var fieldIDs = Set<RecordID>()
        for f in r.customFields {
            try nonBlank(f.label, "Custom field label")
            try maxBytes(f.label, 128, "Custom field label")
            try maxBytes(f.value, RecordLimits.maxSecretBytes, "Custom field '\(f.label)'")
            guard fieldIDs.insert(f.id).inserted else { throw VaultError.duplicateRecordID }
        }

        guard r.createdAt >= 0, r.updatedAt >= r.createdAt else {
            throw VaultError.validationFailed(field: "Timestamps", reason: "inconsistent")
        }
        guard r.revision >= 1 else { throw VaultError.validationFailed(field: "Revision", reason: "must be at least 1") }
        if let d = r.deletedAt, d < 0 { throw VaultError.validationFailed(field: "Deleted", reason: "invalid time") }

        switch r.payload {
        case let .password(username, password, website):
            try nonEmpty(password, "Password")
            try maxBytes(password, RecordLimits.maxSecretBytes, "Password")
            try maxBytes(username, RecordLimits.maxShortFieldBytes, "Username")
            try maxBytes(website, RecordLimits.maxShortFieldBytes, "Website")
        case let .apiKey(provider, key, environment):
            try nonEmpty(key, "Key")
            try maxBytes(key, RecordLimits.maxSecretBytes, "Key")
            try maxBytes(provider, RecordLimits.maxShortFieldBytes, "Provider")
            try maxBytes(environment, RecordLimits.maxShortFieldBytes, "Environment")
        case let .recoveryCodes(codes):
            guard !codes.isEmpty else { throw VaultError.validationFailed(field: "Codes", reason: "add at least one code") }
            guard codes.count <= RecordLimits.maxRecoveryCodes else {
                throw VaultError.validationFailed(field: "Codes", reason: "at most \(RecordLimits.maxRecoveryCodes)")
            }
            var ids = Set<RecordID>()
            for c in codes {
                try nonEmpty(c.value, "Code")
                try maxBytes(c.value, RecordLimits.maxRecoveryCodeBytes, "Code")
                guard !c.value.contains(where: \.isNewline) else {
                    throw VaultError.validationFailed(field: "Code", reason: "one code per line")
                }
                guard ids.insert(c.id).inserted else { throw VaultError.duplicateRecordID }
            }
        case let .sshPrivateKey(keyText, publicKey):
            try nonEmpty(keyText, "Private key")
            try maxBytes(keyText, RecordLimits.maxSSHKeyBytes, "Private key")
            try maxBytes(publicKey, RecordLimits.maxSecretBytes, "Public key")
        case let .secureNote(content):
            try nonEmpty(content, "Note")
            try maxBytes(content, RecordLimits.maxNoteBytes, "Note")
        case let .totp(params, issuer, account):
            try params.validate()
            try maxBytes(issuer, RecordLimits.maxShortFieldBytes, "Issuer")
            try maxBytes(account, RecordLimits.maxShortFieldBytes, "Account")
        }
    }

    /// Non-blocking format hints. A value that looks unusual is still accepted.
    public static func warnings(_ r: VaultRecord) -> [String] {
        var w: [String] = []
        switch r.payload {
        case let .sshPrivateKey(keyText, _):
            if !keyText.contains("-----BEGIN") {
                w.append("This doesn't look like a PEM/OpenSSH private key. It was saved exactly as entered.")
            }
            if keyText.contains("-----BEGIN"), !keyText.contains("-----END") {
                w.append("The key has a BEGIN line but no END line; it may be incomplete.")
            }
        case let .totp(p, _, _):
            if p.secret.count < 16 {
                w.append("This TOTP secret is shorter than the 128 bits RFC 4226 recommends. That's common and works fine.")
            }
        case let .password(_, password, _):
            if password != password.trimmingCharacters(in: .whitespacesAndNewlines) {
                w.append("The password starts or ends with whitespace. It was kept exactly as entered.")
            }
        default: break
        }
        return w
    }

    private static func nonEmpty(_ s: String, _ field: String) throws {
        guard !s.isEmpty else { throw VaultError.validationFailed(field: field, reason: "is required") }
    }

    private static func nonBlank(_ s: String, _ field: String) throws {
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VaultError.validationFailed(field: field, reason: "is required")
        }
    }

    private static func maxBytes(_ s: String, _ limit: Int, _ field: String) throws {
        guard s.utf8.count <= limit else {
            throw VaultError.validationFailed(field: field, reason: "is too long (max \(limit) bytes)")
        }
    }
}

// MARK: - CBOR codec

public enum RecordCodec {
    public static func encode(_ r: VaultRecord) -> CBOR {
        var m: [String: CBOR] = [
            "id": .bytes(r.id.bytes),
            "v": .unsigned(VaultRecord.schemaVersion),
            "kind": .text(r.kind.rawValue),
            "title": .text(r.title),
            "payload": encodePayload(r.payload),
            "notes": .text(r.notes),
            "tags": .array(r.tags.map { .text($0) }),
            "fields": .array(r.customFields.map {
                .map(["id": .bytes($0.id.bytes), "label": .text($0.label), "value": .text($0.value), "concealed": .bool($0.concealed)])
            }),
            "created": .int(r.createdAt),
            "updated": .int(r.updatedAt),
            "rev": .unsigned(r.revision),
            "origin": .bytes(r.originVault.bytes),
        ]
        if let d = r.deletedAt { m["deleted"] = .int(d) }
        return .map(m)
    }

    public static func encodeBytes(_ r: VaultRecord) -> Data { CBOREncoder.encode(encode(r)) }

    private static func encodePayload(_ p: SecretPayload) -> CBOR {
        switch p {
        case let .password(u, pw, w):
            return .map(["username": .text(u), "password": .text(pw), "website": .text(w)])
        case let .apiKey(prov, key, env):
            return .map(["provider": .text(prov), "key": .text(key), "environment": .text(env)])
        case let .recoveryCodes(codes):
            return .map(["codes": .array(codes.map {
                .map(["id": .bytes($0.id.bytes), "value": .text($0.value), "used": .bool($0.used)])
            })])
        case let .sshPrivateKey(k, pub):
            return .map(["keyText": .text(k), "publicKey": .text(pub)])
        case let .secureNote(c):
            return .map(["content": .text(c)])
        case let .totp(params, issuer, account):
            return .map([
                "secret": .bytes(params.secret),
                "algorithm": .text(params.algorithm.rawValue),
                "digits": .unsigned(UInt64(params.digits)),
                "period": .unsigned(UInt64(params.period)),
                "issuer": .text(issuer),
                "account": .text(account),
            ])
        }
    }

    /// Strict decode followed by full validation.
    public static func decode(_ value: CBOR) throws -> VaultRecord {
        var f = try CBORFields(value, ctx: "record")
        let version = try f.required("v").asUInt("record.v")
        guard version == VaultRecord.schemaVersion else {
            throw VaultError.unsupportedVersion("record schema \(version)")
        }
        let id = try RecordID(bytes: f.required("id").asBytes("record.id"))
        guard let kind = SecretKind(rawValue: try f.required("kind").asText("record.kind")) else {
            throw VaultError.unsupportedVersion("unknown record kind")
        }
        let payload = try decodePayload(f.required("payload"), kind: kind)
        let fields = try f.required("fields").asArray("record.fields").map { item -> CustomField in
            var cf = try CBORFields(item, ctx: "field")
            let field = CustomField(
                id: try RecordID(bytes: cf.required("id").asBytes("field.id")),
                label: try cf.required("label").asText("field.label"),
                value: try cf.required("value").asText("field.value"),
                concealed: try cf.required("concealed").asBool("field.concealed"))
            try cf.finish()
            return field
        }
        let record = VaultRecord(
            id: id,
            title: try f.required("title").asText("record.title"),
            payload: payload,
            notes: try f.required("notes").asText("record.notes"),
            tags: try f.required("tags").asArray("record.tags").map { try $0.asText("tag") },
            customFields: fields,
            createdAt: try f.required("created").asInt64("record.created"),
            updatedAt: try f.required("updated").asInt64("record.updated"),
            revision: try f.required("rev").asUInt("record.rev"),
            deletedAt: try f.optional("deleted").map { try $0.asInt64("record.deleted") },
            originVault: try RecordID(bytes: f.required("origin").asBytes("record.origin")))
        try f.finish()
        try RecordValidator.validate(record)
        return record
    }

    public static func decodeBytes(_ data: Data) throws -> VaultRecord {
        guard data.count <= RecordLimits.maxEncodedRecordBytes else {
            throw VaultError.resourceLimitExceeded("record larger than 1 MiB")
        }
        return try decode(CBORDecoder.decode(data))
    }

    private static func decodePayload(_ v: CBOR, kind: SecretKind) throws -> SecretPayload {
        var f = try CBORFields(v, ctx: "payload")
        let p: SecretPayload
        switch kind {
        case .password:
            p = .password(
                username: try f.required("username").asText("username"),
                password: try f.required("password").asText("password"),
                website: try f.required("website").asText("website"))
        case .apiKey:
            p = .apiKey(
                provider: try f.required("provider").asText("provider"),
                key: try f.required("key").asText("key"),
                environment: try f.required("environment").asText("environment"))
        case .recoveryCodes:
            let codes = try f.required("codes").asArray("codes").map { item -> RecoveryCode in
                var c = try CBORFields(item, ctx: "code")
                let code = RecoveryCode(
                    id: try RecordID(bytes: c.required("id").asBytes("code.id")),
                    value: try c.required("value").asText("code.value"),
                    used: try c.required("used").asBool("code.used"))
                try c.finish()
                return code
            }
            p = .recoveryCodes(codes: codes)
        case .sshPrivateKey:
            p = .sshPrivateKey(
                keyText: try f.required("keyText").asText("keyText"),
                publicKey: try f.required("publicKey").asText("publicKey"))
        case .secureNote:
            p = .secureNote(content: try f.required("content").asText("content"))
        case .totp:
            guard let alg = TOTPAlgorithm(rawValue: try f.required("algorithm").asText("algorithm")) else {
                throw VaultError.malformedInput("unknown TOTP algorithm")
            }
            let digits = try f.required("digits").asUInt("digits")
            let period = try f.required("period").asUInt("period")
            guard digits <= 8, period <= 300 else { throw VaultError.malformedInput("TOTP parameters out of range") }
            p = .totp(
                TOTPParameters(secret: try f.required("secret").asBytes("secret"), algorithm: alg,
                               digits: Int(digits), period: Int(period)),
                issuer: try f.required("issuer").asText("issuer"),
                account: try f.required("account").asText("account"))
        }
        try f.finish()
        return p
    }
}
