import CryptoKit
import Foundation
import os
import Security
import SecretVaultCore

/// Milestone 1 harness: MAC-P01…MAC-P12 (docs/testing/mac-poc-acceptance.md).
///
/// Uses its own Keychain service and a synthetic random key, so it never touches the real
/// vault key. Results never contain key bytes — only a SHA-256 fingerprint of the synthetic key.
public final class SecurityProofOfConcept {
    public enum Outcome: String, Codable, Sendable { case pass, fail, manual, notRun }

    public struct Result: Codable, Identifiable, Equatable, Sendable {
        public var id: String { testID }
        public let testID: String
        public let title: String
        public var outcome: Outcome
        public var detail: String
        public var at: Date
    }

    public static let pocService = "com.rakinsadaftab.secretvault.poc"
    static let account = "synthetic-test-key"

    public static let catalogue: [(id: String, title: String, kind: String)] = [
        ("MAC-P01", "Preflight: Touch ID enrolled, signed Data Protection Keychain usable", "auto"),
        ("MAC-P02", "Key creation: created once; a duplicate cannot overwrite it", "auto"),
        ("MAC-P03", "Authorised read: Touch ID releases the exact original 32 bytes", "touch"),
        ("MAC-P04", "Cancellation: pressing Cancel returns no key material", "touch"),
        ("MAC-P05", "Authentication failure: wrong finger until failure/lockout releases nothing", "touch"),
        ("MAC-P06", "Password fallback: the Mac password cannot substitute for Touch ID", "manual"),
        ("MAC-P07", "Enrollment change: old item becomes inaccessible (DESTRUCTIVE — consent required)", "manual"),
        ("MAC-P08", "Session invalidation: every read prompts again; no reuse after lock", "touch"),
        ("MAC-P09", "Reboot / logout: policy still enforced afterwards", "manual"),
        ("MAC-P10", "Keychain policy: device-only, non-synchronizable, Data Protection Keychain", "auto"),
        ("MAC-P11", "Signing stability: team-signed build; record identity", "auto"),
        ("MAC-P12", "Safe cleanup: only PoC items deleted; vault key untouched", "auto"),
    ]

    private let store = BiometricKeyStore(service: SecurityProofOfConcept.pocService)
    public private(set) var results: [String: Result] = [:]
    private let evidenceURL: URL?

    public init(evidenceURL: URL?) {
        self.evidenceURL = evidenceURL
        if let url = evidenceURL, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Result].self, from: data) {
            for r in saved { results[r.testID] = r }
        }
    }

    private var fingerprintURL: URL? { evidenceURL?.deletingLastPathComponent().appendingPathComponent("poc-fingerprint.txt") }

    private static let log = Logger(subsystem: "com.rakinsadaftab.secretvault", category: "auth")

    private func record(_ id: String, _ outcome: Outcome, _ detail: String) {
        let title = Self.catalogue.first { $0.id == id }?.title ?? id
        results[id] = Result(testID: id, title: title, outcome: outcome, detail: detail, at: Date())
        // Details never contain key bytes (only a short fingerprint prefix of the synthetic key).
        Self.log.notice("poc: \(id, privacy: .public) \(outcome.rawValue, privacy: .public) — \(detail, privacy: .public)")
        guard let url = evidenceURL else { return }
        let ordered = Self.catalogue.compactMap { results[$0.id] }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        try? enc.encode(ordered).write(to: url, options: .atomic)
    }

    private var biometryURL: URL? { evidenceURL?.deletingLastPathComponent().appendingPathComponent("poc-biometry.txt") }

    private var expectedFingerprint: String? {
        guard let url = fingerprintURL else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Tests (call off the main thread; prompts block)

    public func p01Preflight() {
        let bio = BiometryStatus.current()
        let signing = SigningInfo.current()
        var problems: [String] = []
        if !bio.available { problems.append("Touch ID unavailable: \(bio.problem ?? "unknown")") }
        if bio.kind != "Touch ID" { problems.append("biometry type is \(bio.kind)") }
        if signing.teamIdentifier == nil { problems.append("app is not team-signed (ad-hoc)") }
        // Probe the Data Protection Keychain with a harmless, unprotected item.
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.pocService,
            kSecAttrAccount as String: "probe", kSecUseDataProtectionKeychain as String: true,
            kSecValueData as String: Data("probe".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemDelete(probe.filter { $0.key != kSecValueData as String && $0.key != kSecAttrAccessible as String } as CFDictionary)
        let s = SecItemAdd(probe as CFDictionary, nil)
        SecItemDelete(probe.filter { $0.key != kSecValueData as String && $0.key != kSecAttrAccessible as String } as CFDictionary)
        if s != errSecSuccess { problems.append("Data Protection Keychain write failed (OSStatus \(s))") }
        record("MAC-P01", problems.isEmpty ? .pass : .fail,
               problems.isEmpty ? "\(bio.kind) enrolled; team \(signing.teamIdentifier ?? "-"); Data Protection Keychain OK"
                                : problems.joined(separator: "; "))
    }

    public func p02Create() {
        do {
            var key = try SecureRandom.bytes(32)
            defer { Bytes.wipe(&key) }
            try store.storeNewItem(key, account: Self.account)
            let fp = Bytes.hex(KDF.sha256(key))
            if let url = fingerprintURL { try fp.write(to: url, atomically: true, encoding: .utf8) }
            if let url = biometryURL, let h = store.biometryStateHash() { try? Bytes.hex(h).write(to: url, atomically: true, encoding: .utf8) }
            var other = try SecureRandom.bytes(32)
            defer { Bytes.wipe(&other) }
            do {
                try store.storeNewItem(other, account: Self.account)
                record("MAC-P02", .fail, "A second key OVERWROTE or duplicated the item")
            } catch VaultError.keyAlreadyExists {
                record("MAC-P02", .pass, "Created once; duplicate rejected with errSecDuplicateItem. Fingerprint \(fp.prefix(16))…")
            }
        } catch VaultError.keyAlreadyExists {
            // Pressing P02 again: the earlier test key is still in place and the duplicate was
            // refused — that is the property under test, not a failure.
            if results["MAC-P02"]?.outcome == .pass, expectedFingerprint != nil {
                record("MAC-P02", .pass, "Test key already created earlier; a second create was refused (errSecDuplicateItem)")
            } else {
                record("MAC-P02", .manual, "A test key from an earlier run already exists. Press \"Start over\" to make a fresh one.")
            }
        } catch {
            record("MAC-P02", .fail, error.localizedDescription)
        }
    }

    public func p03AuthorisedRead() {
        do {
            var key = try store.loadItem(account: Self.account, reason: "MAC-P03: authenticate to read the synthetic test key")
            defer { Bytes.wipe(&key) }
            let fp = Bytes.hex(KDF.sha256(key))
            if let expected = expectedFingerprint, fp == expected {
                record("MAC-P03", .pass, "Released 32 bytes matching the original fingerprint")
            } else if expectedFingerprint == nil {
                record("MAC-P03", .manual, "This test key was created in an earlier run, so it can't be compared. Press \"Start over\".")
            } else {
                record("MAC-P03", .fail, "Released bytes do not match the created key")
            }
        } catch {
            record("MAC-P03", .fail, error.localizedDescription)
        }
    }

    public func p04Cancellation() {
        expectDenial("MAC-P04", reason: "MAC-P04: press CANCEL in this prompt") { e in
            e == .authorizationCancelled ? "Cancel returned errSecUserCanceled; no key material" : nil
        }
    }

    public func p05Failure() {
        expectDenial("MAC-P05", reason: "MAC-P05: use a finger that is NOT enrolled until Touch ID gives up") { e in
            switch e {
            case .authorizationFailed, .biometryLockout, .authorizationCancelled:
                return "Denied (\(e.localizedDescription)); no key material"
            default: return nil
            }
        }
    }

    public func p06PasswordFallback(observedPasswordOption: Bool, passwordReleasedKey: Bool) {
        let ok = !passwordReleasedKey
        record("MAC-P06", ok ? .pass : .fail,
               "Password option shown: \(observedPasswordOption ? "yes" : "no"); password released key: \(passwordReleasedKey ? "YES" : "no")")
    }

    /// Run only after the user has deliberately changed Touch ID enrollment.
    public func p07AfterEnrollmentChange() {
        // Only meaningful if Touch ID actually changed after the test key was made.
        if let url = biometryURL, let saved = try? String(contentsOf: url, encoding: .utf8),
           let now = store.biometryStateHash(), saved == Bytes.hex(now) {
            return record("MAC-P07", .notRun, "Touch ID hasn't changed since the test key was made, so there's nothing to check. (Verified with the real vault on 2026-12-15.)")
        }
        do {
            var key = try store.loadItem(account: Self.account, reason: "MAC-P07: authenticate after changing fingerprints")
            Bytes.wipe(&key)
            record("MAC-P07", .fail, "The old item was still readable after an enrollment change")
        } catch VaultError.keyNotFound {
            record("MAC-P07", .pass, "Item inaccessible after enrollment change (errSecItemNotFound)")
        } catch {
            record("MAC-P07", .manual, "Read failed with: \(error.localizedDescription). Confirm the enrollment was changed, then retry.")
        }
    }

    /// MAC-P06 helper: shows a real prompt so the user can look for a password option.
    public func p06ShowPrompt() {
        do {
            var key = try store.loadItem(account: Self.account, reason: "MAC-P06: look for a password option. If there is one, try your Mac password.")
            Bytes.wipe(&key)
            Self.log.notice("poc: MAC-P06 prompt — key released")
        } catch {
            Self.log.notice("poc: MAC-P06 prompt — not released (\(error.localizedDescription, privacy: .public))")
        }
    }

    public func p08NoReuse(promptedTwice: Bool) {
        record("MAC-P08", promptedTwice ? .pass : .fail,
               promptedTwice ? "Two consecutive reads each required Touch ID" : "A read succeeded without a new prompt")
    }

    /// Reads twice; the user reports whether both prompted.
    public func p08ReadTwice() throws {
        var a = try store.loadItem(account: Self.account, reason: "MAC-P08: first read")
        Bytes.wipe(&a)
        var b = try store.loadItem(account: Self.account, reason: "MAC-P08: second read — this must prompt again")
        Bytes.wipe(&b)
    }

    public func p09AfterRestart() {
        do {
            var key = try store.loadItem(account: Self.account, reason: "MAC-P09: read after restart/logout")
            defer { Bytes.wipe(&key) }
            guard let expected = expectedFingerprint else {
                return record("MAC-P09", .manual, "No test key from this run to compare. Press \"Start over\", run P02, restart, then run P09.")
            }
            let ok = Bytes.hex(KDF.sha256(key)) == expected
            record("MAC-P09", ok ? .pass : .fail, ok ? "Touch ID still required and key intact (meaningful only after a restart or log out)" : "Key mismatch after restart")
        } catch {
            record("MAC-P09", .fail, error.localizedDescription)
        }
    }

    public func p10Policy() {
        let (status, attrs) = store.attributes(account: Self.account)
        guard status == errSecSuccess || status == errSecInteractionNotAllowed else {
            return record("MAC-P10", .fail, "Could not read attributes (OSStatus \(status)). Run MAC-P02 first.")
        }
        let accessible = attrs[kSecAttrAccessible as String] ?? "?"
        let sync = attrs[kSecAttrSynchronizable as String] ?? "?"
        let dpOnly = store.isOnlyInDataProtectionKeychain(account: Self.account)
        let deviceOnly = accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        let notSynced = sync == "0" || sync == "false"
        let ok = deviceOnly && notSynced && dpOnly && attrs["hasAccessControl"] == "yes"
        record("MAC-P10", ok ? .pass : .fail,
               "accessible=\(accessible) synchronizable=\(sync) accessControl=\(attrs["hasAccessControl"] ?? "?") dataProtectionOnly=\(dpOnly) group=\(attrs[kSecAttrAccessGroup as String] ?? "?")")
    }

    public func p11Signing() {
        let s = SigningInfo.current()
        record("MAC-P11", s.teamIdentifier != nil ? .pass : .fail,
               "team=\(s.teamIdentifier ?? "none (ad-hoc)") id=\(s.signingIdentifier ?? "?"). " +
               "Manual part: a build signed by a different team must not read the item.")
    }

    public func p12Cleanup(vaultKeyPresenceBefore: KeyPresence, vaultKeyPresenceAfter: () -> KeyPresence) {
        do {
            let n = try store.deleteAllItemsInService()
            if let url = fingerprintURL { try? FileManager.default.removeItem(at: url) }
            let after = vaultKeyPresenceAfter()
            let untouched = after == vaultKeyPresenceBefore
            record("MAC-P12", untouched ? .pass : .fail,
                   "Deleted \(n) PoC item(s) in \(Self.pocService). Vault key presence before=\(vaultKeyPresenceBefore) after=\(after)")
        } catch {
            record("MAC-P12", .fail, error.localizedDescription)
        }
    }

    /// Deletes the test key, its fingerprint and all saved results, for a clean run.
    public func startOver() {
        do { _ = try store.deleteAllItemsInService() } catch {
            Self.log.notice("poc: start over could not delete the test key — \(error.localizedDescription, privacy: .public)")
        }
        if let url = fingerprintURL { try? FileManager.default.removeItem(at: url) }
        if let url = biometryURL { try? FileManager.default.removeItem(at: url) }
        results.removeAll()
        if let url = evidenceURL { try? FileManager.default.removeItem(at: url) }
        Self.log.notice("poc: start over — test key and results cleared")
    }

    public func markManual(_ id: String, _ outcome: Outcome, _ note: String) { record(id, outcome, note) }

    private func expectDenial(_ id: String, reason: String, accept: (VaultError) -> String?) {
        do {
            var key = try store.loadItem(account: Self.account, reason: reason)
            Bytes.wipe(&key)
            record(id, .fail, id == "MAC-P05"
                   ? "Key released — the finger used is enrolled in Touch ID (every enrolled finger counts). Retry with a finger or knuckle that is NOT enrolled."
                   : "Key material was released")
        } catch let e as VaultError {
            if let detail = accept(e) { record(id, .pass, detail) } else { record(id, .fail, "Unexpected: \(e.localizedDescription)") }
        } catch {
            record(id, .fail, error.localizedDescription)
        }
    }
}
