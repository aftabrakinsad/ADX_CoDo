import Foundation
import Security
import SecretVaultCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - Clipboard

/// Explicit, best-effort clipboard handling (ADR-012).
///
/// macOS: copying is disabled until the user opts in, because the general pasteboard takes part
/// in Universal Clipboard and the app cannot opt a single write out of it. Copies are marked
/// with the nspasteboard.org Concealed/Transient types (respected by most clipboard managers)
/// and cleared after a delay **only if** the clipboard still holds our item (changeCount check).
/// iOS/iPadOS: items are local-only and expire.
@MainActor
public final class SecureClipboard {
    public static let shared = SecureClipboard()

    #if os(macOS)
    private let pasteboard: NSPasteboard
    private var ownedChangeCount: Int?
    #endif
    private var clearTask: Task<Void, Never>?

    #if os(macOS)
    public init(pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }
    #else
    public init() {}
    #endif

    public func copy(_ value: String, clearAfter seconds: Int) {
        clearTask?.cancel()
        #if os(macOS)
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        ownedChangeCount = pasteboard.changeCount
        #elseif os(iOS)
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: value]], options: [
            .localOnly: true,
            .expirationDate: Date().addingTimeInterval(TimeInterval(seconds)),
        ])
        #endif
        clearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.clearIfStillOwned()
        }
    }

    /// Clears the clipboard only if it still contains what we copied. Called on lock and quit too.
    @discardableResult
    public func clearIfStillOwned() -> Bool {
        clearTask?.cancel()
        #if os(macOS)
        guard let owned = ownedChangeCount, pasteboard.changeCount == owned else {
            ownedChangeCount = nil
            return false
        }
        pasteboard.clearContents()
        ownedChangeCount = nil
        return true
        #else
        return false   // iOS expiration handles clearing
        #endif
    }

    public var holdsOurCopy: Bool {
        #if os(macOS)
        return ownedChangeCount != nil && pasteboard.changeCount == ownedChangeCount
        #else
        return false
        #endif
    }
}

// MARK: - File protection

public enum FileProtection {
    /// Asks the OS not to include the file or folder in Time Machine / iCloud backups.
    /// Advisory only (ADR-013): re-applied after every save because some file operations reset it.
    public static func excludeFromBackup(_ url: URL) throws {
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try u.setResourceValues(values)
    }

    public static func isExcludedFromBackup(_ url: URL) -> Bool? {
        try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
    }

    public static func posixPermissions(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
    }

    /// Application Support/SecretVault, created with owner-only permissions and excluded from backup.
    public static func vaultDirectory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("SecretVault", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try excludeFromBackup(dir)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dir.path)
        #endif
        return dir
    }
}

// MARK: - Code signing (MAC-P11)

public struct SigningInfo: Equatable, Sendable {
    public let teamIdentifier: String?
    public let signingIdentifier: String?
    public let isAdHoc: Bool

    public static func current() -> SigningInfo {
        #if os(macOS)
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
            return SigningInfo(teamIdentifier: nil, signingIdentifier: nil, isAdHoc: true)
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            return SigningInfo(teamIdentifier: nil, signingIdentifier: nil, isAdHoc: true)
        }
        var info: CFDictionary?
        SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let dict = info as? [String: Any] ?? [:]
        let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        let ident = dict[kSecCodeInfoIdentifier as String] as? String
        return SigningInfo(teamIdentifier: team, signingIdentifier: ident, isAdHoc: team == nil)
        #else
        return SigningInfo(teamIdentifier: nil, signingIdentifier: Bundle.main.bundleIdentifier, isAdHoc: false)
        #endif
    }
}
