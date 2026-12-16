import Foundation

public enum KeyPresence: Equatable, Sendable {
    case present
    case missing
    case unknown(Int32)
}

/// Where the vault root key (VRK) lives. The production implementation is
/// `BiometricKeyStore` (SecretVaultApple): a device-only Keychain item whose access
/// control requires the current Touch ID enrollment. Calls may block while the system
/// shows an authentication prompt, so never call them on the main thread.
public protocol VaultKeyStore: AnyObject {
    /// Stores a new key. Must fail with `.keyAlreadyExists` rather than overwrite.
    func storeNewKey(_ key: Data, vaultID: VaultID, generation: UInt16) throws
    /// Releases the key after the platform's authentication succeeds.
    func loadKey(vaultID: VaultID, generation: UInt16, reason: String) throws -> Data
    /// Reports whether the item exists, without prompting.
    func presence(vaultID: VaultID, generation: UInt16) -> KeyPresence
    func deleteKey(vaultID: VaultID, generation: UInt16) throws
    /// A hash of the device's current biometric enrollment, or nil if unknown. Only used to tell
    /// the user "your fingerprints changed"; it never grants anything.
    func biometryStateHash() -> Data?
}

extension VaultKeyStore {
    public func biometryStateHash() -> Data? { nil }
}

/// Test double. Can simulate cancellation, failure, lockout and enrollment changes.
public final class InMemoryKeyStore: VaultKeyStore {
    public enum Behaviour { case succeed, cancel, fail, lockout, invalidated }
    public var behaviour: Behaviour = .succeed
    public private(set) var loadCount = 0
    /// Simulated enrollment state for tests.
    public var biometryState: Data?
    public func biometryStateHash() -> Data? { biometryState }
    private var items: [String: Data] = [:]

    public init() {}

    private func name(_ v: VaultID, _ g: UInt16) -> String { "\(v)-g\(g)" }

    public func storeNewKey(_ key: Data, vaultID: VaultID, generation: UInt16) throws {
        guard items[name(vaultID, generation)] == nil else { throw VaultError.keyAlreadyExists }
        items[name(vaultID, generation)] = key
    }

    public func loadKey(vaultID: VaultID, generation: UInt16, reason: String) throws -> Data {
        loadCount += 1
        switch behaviour {
        case .cancel: throw VaultError.authorizationCancelled
        case .fail: throw VaultError.authorizationFailed
        case .lockout: throw VaultError.biometryLockout
        case .invalidated:
            items.removeAll()
            throw VaultError.keyNotFound
        case .succeed:
            guard let k = items[name(vaultID, generation)] else { throw VaultError.keyNotFound }
            return k
        }
    }

    public func presence(vaultID: VaultID, generation: UInt16) -> KeyPresence {
        items[name(vaultID, generation)] == nil ? .missing : .present
    }

    public func deleteKey(vaultID: VaultID, generation: UInt16) throws {
        items[name(vaultID, generation)] = nil
    }

    public var itemCount: Int { items.count }
}
