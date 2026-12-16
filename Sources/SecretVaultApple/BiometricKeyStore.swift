import CryptoKit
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

    /// Optional in-window presentation of the biometric check (macOS).
    ///
    /// When set, `promptWillBegin` is called on the main thread with the LAContext that is about
    /// to be evaluated, so the app can bind it to an `LAAuthenticationView` inside its own window.
    /// The system then shows the Touch ID request in that view instead of a separate dialog,
    /// which on macOS can open on a different Space (e.g. when the app is full screen) and
    /// never be seen. `promptDidEnd` is called on the main thread afterwards. Authentication is
    /// still enforced by the Keychain item's access control; this only changes where it's shown.
    public struct PromptPresenter: Sendable {
        public let willBegin: @Sendable (LAContext, String) -> Void
        public let didEnd: @Sendable () -> Void
        public init(willBegin: @escaping @Sendable (LAContext, String) -> Void,
                    didEnd: @escaping @Sendable () -> Void) {
            self.willBegin = willBegin; self.didEnd = didEnd
        }
    }

    private let presenterLock = NSLock()
    private var _presenter: PromptPresenter?
    public var presenter: PromptPresenter? {
        get { presenterLock.lock(); defer { presenterLock.unlock() }; return _presenter }
        set { presenterLock.lock(); _presenter = newValue; presenterLock.unlock() }
    }

    public init(service: String = BiometricKeyStore.vaultService) {
        self.service = service
    }

    /// SHA-256 of the current biometric enrollment state (changes when a fingerprint or face is
    /// added or removed). Used only to tell the user "your fingerprints changed" (ADR-021).
    public func biometryStateHash() -> Data? {
        let context = LAContext()
        defer { context.invalidate() }
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return nil }
        let state: Data?
        if #available(macOS 15.0, iOS 18.0, *) {
            state = context.domainState.biometry.stateHash
        } else {
            state = context.evaluatedPolicyDomainState
        }
        guard let state, !state.isEmpty else { return nil }
        return Data(SHA256.hash(data: state))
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
        defer { context.invalidate() }

        var evaluatedInWindow = false
        if let presenter, !Thread.isMainThread {
            // Don't ask for a fingerprint for a key that isn't there.
            if case .missing = presence(account: account) { throw VaultError.keyNotFound }
            DispatchQueue.main.sync { presenter.willBegin(context, reason) }
            defer { DispatchQueue.main.async { presenter.didEnd() } }
            Thread.sleep(forTimeInterval: 0.25)   // let the in-window view attach to the context
            Self.log.notice("keychain: evaluating access control in-window")
            try Self.evaluate(context, reason: reason)
            evaluatedInWindow = true
        }

        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext as String] = context
        var result: CFTypeRef?
        Self.log.notice("keychain: requesting vault key (biometric prompt expected)")
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        Self.log.notice("keychain: request finished, OSStatus \(status, privacy: .public)")
        guard status == errSecSuccess else {
            if status == errSecAuthFailed, Self.isLockedOut() { throw VaultError.biometryLockout }
            // The fingerprint was just accepted for this very access control, yet the item refuses
            // it: the item is still bound to the previous enrollment, i.e. the key is gone.
            if evaluatedInWindow, status == errSecAuthFailed { throw VaultError.keyNotFound }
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
        // A sandboxed app may get "not found" or "not allowed" from the legacy keychain; either
        // way the item isn't there. Only finding it would be a failure.
        return SecItemCopyMatching(legacy as CFDictionary, &result) != errSecSuccess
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
        // Counting is best-effort: Touch ID-protected items may answer "interaction not allowed"
        // here. That must not stop the delete below (it used to, so "Start over" kept the key).
        _ = SecItemCopyMatching(query as CFDictionary, &result)
        let count = (result as? [[String: Any]])?.count ?? 0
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

    /// Evaluates the same access control the key item carries (`.biometryCurrentSet`) on `context`.
    /// The Keychain still checks that the evaluated context satisfies the item's ACL.
    static func evaluate(_ context: LAContext, reason: String) throws {
        let ac = try accessControl()
        final class Outcome: @unchecked Sendable { var error: Error? }
        let outcome = Outcome()
        let done = DispatchSemaphore(value: 0)
        context.evaluateAccessControl(ac, operation: .useItem, localizedReason: reason) { ok, error in
            if !ok { outcome.error = error ?? LAError(.authenticationFailed) }
            done.signal()   // the semaphore orders the write before the read below
        }
        done.wait()
        guard let failure = outcome.error else { return }
        let code = (failure as? LAError)?.code
        log.notice("keychain: in-window evaluation failed, LAError \(code?.rawValue ?? 0, privacy: .public)")
        switch code {
        case .userCancel?, .appCancel?, .systemCancel?, .userFallback?: throw VaultError.authorizationCancelled
        case .biometryLockout?: throw VaultError.biometryLockout
        case .biometryNotAvailable?, .biometryNotEnrolled?:
            throw VaultError.biometryUnavailable(failure.localizedDescription)
        default:
            #if os(macOS)
            if code == .biometryDisconnected || code == .biometryNotPaired {
                throw VaultError.biometryUnavailable(failure.localizedDescription)
            }
            #endif
            throw VaultError.authorizationFailed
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
