import Foundation
import LocalAuthentication
import os
import Security
import SecretVaultCore

/// Stores the vault root key as a device-only Data Protection Keychain item whose access
/// control requires the *current* Touch ID / Face ID enrollment (`.biometryCurrentSet`).
///
/// The Keychain — not this app — enforces authentication: `SecItemCopyMatching` only returns
/// the key after the system biometric check succeeds. Adding or removing a fingerprint makes
/// the item permanently unreadable (by design); recovery then goes through an encrypted backup.
/// See docs/adr/ADR-002 and ADR-015.
public final class BiometricKeyStore: VaultKeyStore {
    /// Logs only step names and OSStatus codes — never key material or item contents.
    static let log = Logger(subsystem: "com.rakinsadaftab.secretvault", category: "auth")
    public static let vaultService = "com.rakinsadaftab.secretvault.vault-root-key"

    public let service: String

    public init(service: String = BiometricKeyStore.vaultService) {
        self.service = service
    }

    func account(_ vaultID: VaultID, _ generation: UInt16) -> String { "\(vaultID)-g\(generation)" }

    func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
        ]
    }

    static func accessControl() throws -> SecAccessControl {
        var error: Unmanaged<CFError>?
        guard let ac = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, &error)
        else {
            let message = error?.takeRetainedValue().localizedDescription ?? "unknown"
            throw VaultError.biometryUnavailable("could not create access control: \(message)")
        }
        return ac
    }

    // MARK: VaultKeyStore

    public func storeNewKey(_ key: Data, vaultID: VaultID, generation: UInt16) throws {
        try storeNewItem(key, account: account(vaultID, generation))
    }

    public func loadKey(vaultID: VaultID, generation: UInt16, reason: String) throws -> Data {
        try loadItem(account: account(vaultID, generation), reason: reason)
    }

    public func presence(vaultID: VaultID, generation: UInt16) -> KeyPresence {
        presence(account: account(vaultID, generation))
    }

    public func deleteKey(vaultID: VaultID, generation: UInt16) throws {
        try deleteItem(account: account(vaultID, generation))
    }

    // MARK: Item operations (also used by the proof-of-concept harness)

    func storeNewItem(_ data: Data, account: String) throws {
        guard data.count == 32 else { throw VaultError.unsafeParameters("key must be 32 bytes") }
        var query = baseQuery(account: account)
        query[kSecValueData as String] = data
        query[kSecAttrAccessControl as String] = try Self.accessControl()
        query[kSecAttrLabel as String] = "Secret Vault key"
        let status = SecItemAdd(query as CFDictionary, nil)
        Self.log.notice("keychain: stored new vault key, OSStatus \(status, privacy: .public)")
        switch status {
        case errSecSuccess: return
        case errSecDuplicateItem: throw VaultError.keyAlreadyExists   // never overwrite (MAC-P02)
        default: throw Self.map(status)
        }
    }

    func loadItem(account: String, reason: String) throws -> Data {
        let context = LAContext()
        context.localizedReason = reason
        context.localizedFallbackTitle = ""                       // no "Use Password…" button
        context.touchIDAuthenticationAllowableReuseDuration = 0   // never reuse an earlier unlock
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        Self.log.notice("keychain: requesting vault key (biometric prompt expected)")
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        Self.log.notice("keychain: request finished, OSStatus \(status, privacy: .public)")
        defer { context.invalidate() }
        guard status == errSecSuccess else {
            if status == errSecAuthFailed, Self.isLockedOut() { throw VaultError.biometryLockout }
            throw Self.map(status)
        }
        guard let data = result as? Data, data.count == 32 else {
            throw VaultError.integrityFailure("Keychain returned unexpected key material")
        }
        return data
    }

    func presence(account: String) -> KeyPresence {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess, errSecInteractionNotAllowed: return .present
        case errSecItemNotFound: return .missing
        default: return .unknown(status)
        }
    }

    /// Non-secret attributes of an item, for the Keychain policy check (MAC-P10).
    func attributes(account: String) -> (status: OSStatus, attributes: [String: String]) {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        var out: [String: String] = [:]
        if let dict = result as? [String: Any] {
            for key in [kSecAttrAccessible, kSecAttrSynchronizable, kSecAttrAccessGroup, kSecAttrService] {
                if let v = dict[key as String] { out[key as String] = "\(v)" }
            }
            out["hasAccessControl"] = dict[kSecAttrAccessControl as String] != nil ? "yes" : "no"
        }
        return (status, out)
    }

    /// True if the item is visible only through the Data Protection Keychain (not the legacy file keychain).
    func isOnlyInDataProtectionKeychain(account: String) -> Bool {
        var legacy = baseQuery(account: account)
        legacy[kSecUseDataProtectionKeychain as String] = false
        legacy[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        return SecItemCopyMatching(legacy as CFDictionary, &result) == errSecItemNotFound
    }

    func deleteItem(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.map(status) }
    }

    /// Deletes every item under this service (proof-of-concept cleanup only).
    func deleteAllItemsInService() throws -> Int {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        let count = (result as? [[String: Any]])?.count ?? 0
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.map(status) }
        let del = SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
        ] as CFDictionary)
        guard del == errSecSuccess || del == errSecItemNotFound else { throw Self.map(del) }
        return count
    }

    // MARK: Status mapping

    static func map(_ status: OSStatus) -> VaultError {
        switch status {
        case errSecUserCanceled: return .authorizationCancelled
        case errSecAuthFailed: return .authorizationFailed
        case errSecItemNotFound: return .keyNotFound
        case errSecDuplicateItem: return .keyAlreadyExists
        case errSecInteractionNotAllowed: return .authorizationFailed
        case errSecMissingEntitlement:
            return .biometryUnavailable("this build is not signed with a Keychain entitlement (errSecMissingEntitlement). See docs/guides/building.md")
        default: return .keychain(status: status)
        }
    }

    static func isLockedOut() -> Bool {
        var error: NSError?
        _ = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return (error as? LAError)?.code == .biometryLockout
    }
}

public struct BiometryStatus: Equatable, Sendable {
    public let available: Bool
    public let kind: String
    public let problem: String?
    public let lockedOut: Bool
    public let notEnrolled: Bool

    public static func current() -> BiometryStatus {
        let context = LAContext()
        var error: NSError?
        let ok = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let kind: String
        switch context.biometryType {
        case .touchID: kind = "Touch ID"
        case .faceID: kind = "Face ID"
        case .opticID: kind = "Optic ID"
        default: kind = "None"
        }
        let code = (error as? LAError)?.code
        return BiometryStatus(available: ok, kind: kind, problem: error?.localizedDescription,
                              lockedOut: code == .biometryLockout, notEnrolled: code == .biometryNotEnrolled)
    }
}
