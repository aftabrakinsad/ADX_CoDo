import Foundation

/// Every failure the security core can report. Cases never carry secret values.
public enum VaultError: Error, Equatable, Sendable {
    // Cryptography
    case randomGenerationFailed
    case authenticationFailed            // AEAD tag did not verify
    case keyDerivationFailed(String)

    // Encoding / parsing (untrusted input)
    case malformedInput(String)
    case unsupportedVersion(String)
    case unsafeParameters(String)
    case resourceLimitExceeded(String)

    // Records
    case validationFailed(field: String, reason: String)
    case recordNotFound
    case duplicateRecordID

    // Local vault
    case vaultNotFound
    case vaultAlreadyExists
    case integrityFailure(String)
    case writeFailed(String)
    case locked

    // Keys / authentication
    case keyNotFound                     // missing or invalidated by an enrollment change
    case keyAlreadyExists
    case authorizationCancelled
    case authorizationFailed
    case biometryUnavailable(String)
    case biometryLockout
    case keychain(status: Int32)

    // Recovery
    case wrongRecoveryPhrase
    case invalidRecoveryPhrase(String)
    case recoveryPhraseMismatch          // re-entered phrase differs from the vault's phrase

    // Policy
    case policyDenied(String)
    case authorizationRequired           // an edit or delete was attempted without a fresh check
    case tryAgainLater(seconds: Int)     // too many wrong recovery phrases in a row
    case rebindUnavailable               // this vault has no fingerprint-change recovery block
    case importConflictUnresolved
}

extension VaultError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .randomGenerationFailed: return "The system random number generator failed."
        case .authenticationFailed: return "Encrypted data failed its integrity check."
        case .keyDerivationFailed(let m): return "Key derivation failed: \(m)."
        case .malformedInput(let m): return "The data is malformed: \(m)."
        case .unsupportedVersion(let m): return "Unsupported format: \(m)."
        case .unsafeParameters(let m): return "Unsafe or unknown parameters: \(m)."
        case .resourceLimitExceeded(let m): return "Size limit exceeded: \(m)."
        case .validationFailed(let f, let r): return "\(f): \(r)"
        case .tryAgainLater(let s): return "Too many wrong attempts. Try again in \(s < 120 ? "\(s) seconds" : "\((s + 59) / 60) minutes")."
        case .rebindUnavailable: return "This vault can only be recovered from a backup file."
        case .authorizationRequired: return "Confirm with Touch ID or Face ID to change or delete items."
        case .recordNotFound: return "The item no longer exists."
        case .duplicateRecordID: return "Duplicate item identifier."
        case .vaultNotFound: return "No vault exists yet."
        case .vaultAlreadyExists: return "A vault already exists."
        case .integrityFailure(let m): return "Vault integrity check failed: \(m)."
        case .writeFailed(let m): return "Saving failed: \(m). The previous vault is unchanged."
        case .locked: return "The vault is locked."
        case .keyNotFound: return "The vault key is unavailable on this device. This happens after fingerprints or Face ID are changed. Restore from your encrypted backup."
        case .keyAlreadyExists: return "A key for this vault already exists and was not overwritten."
        case .authorizationCancelled: return "Authentication was cancelled."
        case .authorizationFailed: return "Authentication failed."
        case .biometryUnavailable(let m): return "Biometric authentication is unavailable: \(m)."
        case .biometryLockout: return "Biometrics are locked after too many attempts. Unlock your device with its passcode or password, then try again."
        case .keychain(let s): return "Keychain error \(s)."
        case .wrongRecoveryPhrase: return "The recovery phrase is wrong, or the backup was modified."
        case .invalidRecoveryPhrase(let m): return "Invalid recovery phrase: \(m)."
        case .recoveryPhraseMismatch: return "That is not this vault's recovery phrase."
        case .policyDenied(let m): return m
        case .importConflictUnresolved: return "Every conflict needs a decision before importing."
        }
    }
}
