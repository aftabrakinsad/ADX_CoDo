import Foundation

/// Authentication lifecycle (docs/security/state-machine.md).
///
/// The only way into `.unlocked` is `.authSucceeded`, which the engine raises only after the
/// Keychain released the vault key. Cancellation and failure always return to `.locked`.
public enum AuthState: Equatable, Sendable {
    case noVault
    case locked
    case authenticating
    case unlocked
    case recoveryRequired(String)
    case integrityError(String)
}

public enum AuthEvent: Equatable, Sendable {
    case vaultCreated
    case unlockRequested
    case authSucceeded
    case authCancelled
    case authFailed
    case bindingInvalidated          // Keychain item gone (e.g. Touch ID enrollment changed)
    case backgrounded                // app deactivated / hidden
    case systemLocked                // screen lock, sleep, fast user switch
    case idleTimeout
    case userLocked
    case integrityFailure(String)
    case restoreCompleted
    case vaultDestroyed
}

public struct AuthStateMachine: Sendable {
    public private(set) var state: AuthState

    public init(initial: AuthState) { self.state = initial }

    /// Applies an event. Events that are not valid in the current state are ignored
    /// (returns false) — they can never grant access.
    @discardableResult
    public mutating func handle(_ event: AuthEvent) -> Bool {
        let next: AuthState?
        switch (state, event) {
        case (.noVault, .vaultCreated), (.noVault, .restoreCompleted):
            next = .locked

        case (.locked, .unlockRequested):
            next = .authenticating
        case (.locked, .bindingInvalidated), (.authenticating, .bindingInvalidated):
            next = .recoveryRequired("The vault key is no longer available on this device.")

        case (.authenticating, .authSucceeded):
            next = .unlocked
        case (.authenticating, .authCancelled), (.authenticating, .authFailed),
             (.authenticating, .backgrounded), (.authenticating, .systemLocked):
            next = .locked

        case (.unlocked, .backgrounded), (.unlocked, .systemLocked),
             (.unlocked, .idleTimeout), (.unlocked, .userLocked):
            next = .locked

        case (.locked, .integrityFailure(let m)), (.authenticating, .integrityFailure(let m)),
             (.unlocked, .integrityFailure(let m)):
            next = .integrityError(m)

        case (.recoveryRequired, .restoreCompleted), (.integrityError, .restoreCompleted):
            next = .locked

        case (_, .vaultDestroyed):
            next = .noVault

        default:
            next = nil
        }
        guard let next else { return false }
        state = next
        return true
    }
}

public enum SensitiveOperation: Equatable, Sendable {
    case reveal          // show a concealed value or a live TOTP code
    case copy
    case export
    case destructive     // purge, empty trash, delete vault, rotate key
    case changeSettings
    case edit            // change an existing item (including ticking off a recovery code)
    case delete          // move an item to the Trash
    case viewDiagnostics // open Security Diagnostics (vault location, key generation, history)
    case developerTools  // open Developer Tools (Touch ID / Keychain self-tests)

    /// Reveal and copy may reuse a recent authentication inside the grace window;
    /// everything else — including every edit and every delete — always needs a fresh check.
    public func requiresFreshAuthorization(lastAuthAt: Int64?, now: Int64, graceSeconds: Int) -> Bool {
        switch self {
        case .reveal, .copy:
            guard let last = lastAuthAt, graceSeconds > 0 else { return true }
            let age = now - last
            return age < 0 || age > Int64(graceSeconds) * 1_000
        case .export, .destructive, .changeSettings, .edit, .delete, .viewDiagnostics, .developerTools:
            return true
        }
    }
}
