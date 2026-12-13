import Security
import XCTest
@testable import SecretVaultApple
@testable import SecretVaultCore
#if os(macOS)
import AppKit
#endif

/// Platform behaviour that can be tested without Touch ID. Keychain + biometric behaviour is
/// covered by the in-app MAC-P harness on real hardware (docs/testing/mac-poc-acceptance.md).
final class PlatformTests: XCTestCase {
    #if os(macOS)
    // PLATFORM-03 (macOS half): clear only if we still own the clipboard.
    @MainActor
    func testClipboardClearsOnlyOwnContent() {
        let pb = NSPasteboard(name: NSPasteboard.Name("sv-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let clip = SecureClipboard(pasteboard: pb)

        clip.copy("synthetic-secret", clearAfter: 60)
        XCTAssertEqual(pb.string(forType: .string), "synthetic-secret")
        XCTAssertNotNil(pb.data(forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")))
        XCTAssertTrue(clip.holdsOurCopy)
        XCTAssertTrue(clip.clearIfStillOwned())
        XCTAssertNil(pb.string(forType: .string))

        clip.copy("synthetic-secret", clearAfter: 60)
        pb.clearContents()
        pb.setString("something the user copied later", forType: .string)
        XCTAssertFalse(clip.clearIfStillOwned(), "must not clear another app's content")
        XCTAssertEqual(pb.string(forType: .string), "something the user copied later")
    }

    @MainActor
    func testClipboardAutoClear() async throws {
        let pb = NSPasteboard(name: NSPasteboard.Name("sv-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let clip = SecureClipboard(pasteboard: pb)
        clip.copy("synthetic", clearAfter: 1)
        try await Task.sleep(nanoseconds: 1_600_000_000)
        XCTAssertNil(pb.string(forType: .string))
    }
    #endif

    // PLATFORM-02: backup exclusion attribute applied.
    func testBackupExclusion() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("vault.svdb")
        try Data("x".utf8).write(to: file)
        XCTAssertNotEqual(FileProtection.isExcludedFromBackup(file), true)
        try FileProtection.excludeFromBackup(file)
        XCTAssertEqual(FileProtection.isExcludedFromBackup(file), true)
    }

    func testKeychainStatusMapping() {
        XCTAssertEqual(BiometricKeyStore.map(errSecUserCanceled), .authorizationCancelled)
        XCTAssertEqual(BiometricKeyStore.map(errSecAuthFailed), .authorizationFailed)
        XCTAssertEqual(BiometricKeyStore.map(errSecItemNotFound), .keyNotFound)
        XCTAssertEqual(BiometricKeyStore.map(errSecDuplicateItem), .keyAlreadyExists)
        if case .biometryUnavailable = BiometricKeyStore.map(errSecMissingEntitlement) {} else { XCTFail() }
    }

    func testKeychainQueryShape() throws {
        let store = BiometricKeyStore(service: "test.service")
        let q = store.baseQuery(account: "a")
        XCTAssertEqual(q[kSecUseDataProtectionKeychain as String] as? Bool, true)
        XCTAssertEqual(q[kSecAttrSynchronizable as String] as? Bool, false)
        XCTAssertNoThrow(try BiometricKeyStore.accessControl())
        XCTAssertThrowsError(try store.storeNewItem(Data(count: 16), account: "short"))
    }
}
