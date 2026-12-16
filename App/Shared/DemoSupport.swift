#if DEBUG
import Foundation
import SecretVaultCore

/// Debug-only demo mode for layout review (screenshots on every screen size).
/// Launch with `-SVDemo <screen>`; optional `-SVDemoReveal`, `-SVDemoSize 900x600` (macOS).
/// Uses a temporary folder, an in-memory key store and synthetic data. Not compiled into Release.
struct DemoConfig {
    static let screens = [
        "onboarding", "phrase", "verify", "locked", "recovery", "integrity",
        "sidebar", "list", "trash", "detail-password", "detail-totp", "detail-codes", "detail-ssh", "detail-note",
        "editor-password", "editor-totp", "editor-codes", "export", "import", "drill", "settings", "diagnostics",
        "enable-relink", "developer-tools", "about", "about-end",
    ]

    let screen: String
    let revealAll: Bool
    let windowSize: CGSize?

    static func fromLaunchArguments() -> DemoConfig? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-SVDemo"), i + 1 < args.count else { return nil }
        var size: CGSize?
        if let j = args.firstIndex(of: "-SVDemoSize"), j + 1 < args.count {
            let parts = args[j + 1].split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { size = CGSize(width: parts[0], height: parts[1]) }
        }
        return DemoConfig(screen: args[i + 1], revealAll: args.contains("-SVDemoReveal"), windowSize: size)
    }

    var onboardingStep: OnboardingView.Step {
        switch screen {
        case "phrase": return .phrase
        case "verify": return .verify
        default: return .welcome
        }
    }

    var filter: SidebarFilter { screen == "trash" ? .trash : .all }

    enum Column { case sidebar, content, detail }
    var compactColumn: Column {
        if screen == "sidebar" { return .sidebar }
        if screen.hasPrefix("detail") || screen.hasPrefix("editor") { return .detail }
        return .content
    }

    @MainActor
    func sheet(model: AppModel) -> ActiveSheet? {
        switch screen {
        case "editor-password", "editor-totp", "editor-codes":
            guard let id = model.selection, let r = model.records.first(where: { $0.id == id }) else { return nil }
            return .edit(r, isNew: false)
        case "export": return .export
        case "import": return .importBackup
        case "drill": return .drill
        case "settings": return .settings
        case "diagnostics": return .diagnostics
        case "enable-relink": return .enableRelink
        case "developer-tools": return .developerTools
        case "about", "about-end": return .about
        default: return nil
        }
    }
}

enum DemoData {
    static let phrase = try! RecoveryPhrase(parsing: "abacus zoom staple ladder violin nephew")

    /// Returns the record to select and, for the import screen, a ready-made plan with conflicts.
    static func populate(engine e: VaultEngine, keys: InMemoryKeyStore, config: DemoConfig) throws -> (RecordID?, ImportPlan?) {
        switch config.screen {
        case "onboarding", "phrase", "verify": return (nil, nil)
        default: break
        }
        keys.biometryState = Data(repeating: 0xA1, count: 32)
        try e.createVault(phrase: phrase)
        if config.screen == "locked" || config.screen == "touchid" { return (nil, nil) }
        if config.screen == "recovery" {
            keys.biometryState = Data(repeating: 0xB2, count: 32)   // "fingerprints changed"
            keys.behaviour = .invalidated
            try? e.unlock()
            return (nil, nil)
        }
        try e.unlock()
        var ids: [String: RecordID] = [:]
        func add(_ key: String, _ kind: SecretKind, _ title: String, tags: [String] = [], notes: String = "",
                 fields: [CustomField] = [], _ payload: SecretPayload) throws {
            var r = try e.makeNewRecord(kind: kind, title: title)
            r.payload = payload
            r.tags = tags
            r.notes = notes
            r.customFields = fields
            try e.save(r)
            ids[key] = r.id
        }
        try add("password", .password, "GitHub — personal account with a deliberately long title to test wrapping",
                tags: ["dev", "work", "2fa-enabled"],
                notes: "Recovery email is the old university address. Security key registered in 2025.",
                fields: [CustomField(id: try .random(), label: "PIN", value: "0042", concealed: true),
                         CustomField(id: try .random(), label: "Security question (first school)", value: "Synthetic Elementary", concealed: false)],
                .password(username: "very.long.email.address.for.testing@example-company-domain.com",
                          password: "correct-horse-battery-staple-9!-synthetic",
                          website: "https://github.com/login?return_to=%2Fsettings%2Fsecurity"))
        try add("key", .apiKey, "AWS production deploy key", tags: ["work", "cloud"],
                .apiKey(provider: "Amazon Web Services", key: "EXAMPLE-ACCESS-KEY-ID/" + String(repeating: "not-a-real-secret-synthetic-layout-text-", count: 3),
                        environment: "production"))
        try add("codes", .recoveryCodes, "Discord recovery codes", tags: ["gaming"],
                .recoveryCodes(codes: try (1...10).map { i in
                    RecoveryCode(id: try .random(), value: String(format: "%04d-%04d", i * 1234 % 9999, i * 4321 % 9999), used: i % 4 == 0)
                }))
        try add("totp", .totp, "Google Workspace", tags: ["work", "2fa"],
                .totp(TOTPParameters(secret: Data("12345678901234567890".utf8)), issuer: "Google", account: "alice.longname@example-company-domain.com"))
        try add("ssh", .sshPrivateKey, "Build server (ed25519)", tags: ["dev"],
                .sshPrivateKey(keyText: "-----BEGIN EXAMPLE SSH KEY (SYNTHETIC, NOT A REAL KEY)-----\n" + (0..<8).map { _ in "c3ludGhldGljLWtleS1tYXRlcmlhbC1ub3QtcmVhbC1qdXN0LWZvci1sYXlvdXQ=" }.joined(separator: "\n") + "\n-----END EXAMPLE SSH KEY-----\n",
                               publicKey: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAISyntheticPublicKeyForLayoutTestingOnly build@example"))
        try add("note", .secureNote, "Wi-Fi and router notes",
                .secureNote(content: "Network: Example-Home-5G\nPassword: synthetic-wifi-pass\n\nRouter admin is at 192.168.1.1. Firmware updated Nov 2026.\nGuest network disabled."))
        for (t, u) in [("Uber", "rider@example.com"), ("Netflix", "family@example.com"), ("Bank of Example", "customer-0042"),
                       ("University portal", "student@university.example"), ("Steam", "player.one")] {
            try add(t, .password, t, .password(username: u, password: "synthetic-\(t.count)", website: ""))
        }

        if config.screen == "integrity" {
            e.lock()
            var data = try Data(contentsOf: e.vaultURL)
            data[data.count - 1] ^= 1
            try data.write(to: e.vaultURL)
            try? e.unlock()
            return (nil, nil)
        }
        if config.screen == "trash" {
            try e.moveToTrash(ids["Netflix"]!)
            try e.moveToTrash(ids["Steam"]!)
        }
        var plan: ImportPlan?
        if config.screen == "import" {
            try add("only-in-backup", .secureNote, "Item that only exists in the backup", .secureNote(content: "synthetic"))
            let backup = try e.makeBackup(phrase: phrase)
            try e.moveToTrash(ids["only-in-backup"]!)
            try e.purge([ids["only-in-backup"]!])
            for key in ["password", "Uber", "codes"] {
                var r = try e.record(ids[key]!)
                r.notes += " (edited on this device)"
                try e.authorizeEdit(r.id, reason: "edit a demo item")
                try e.save(r)
            }
            plan = try e.planImport(backup.data, phrase: phrase)
        }
        let selected: RecordID?
        switch config.screen {
        case "detail-password", "editor-password": selected = ids["password"]
        case "detail-totp", "editor-totp": selected = ids["totp"]
        case "detail-codes", "editor-codes": selected = ids["codes"]
        case "detail-ssh": selected = ids["ssh"]
        case "detail-note": selected = ids["note"]
        default: selected = nil
        }
        return (selected, plan)
    }
}
#endif
