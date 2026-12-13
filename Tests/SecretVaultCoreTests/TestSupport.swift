import CryptoKit
import Foundation
import XCTest
@testable import SecretVaultCore

enum Fixture {
    static var directory: URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    static var expected: [String: Any] {
        let d = try! data("expected.json")
        return try! JSONSerialization.jsonObject(with: d) as! [String: Any]
    }

    static func hex(_ key: String) -> Data { Bytes.fromHex(expected[key] as! String)! }

    static var phrase: RecoveryPhrase { try! RecoveryPhrase(parsing: expected["phrase"] as! String) }
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("svtest-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func randomKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

func makeRecord(_ kind: SecretKind = .password, title: String = "Item", vault: VaultID,
                secret: String = "s3cret") throws -> VaultRecord {
    let payload: SecretPayload
    switch kind {
    case .password: payload = .password(username: "user", password: secret, website: "")
    case .apiKey: payload = .apiKey(provider: "p", key: secret, environment: "")
    case .recoveryCodes: payload = .recoveryCodes(codes: [RecoveryCode(id: try .random(), value: secret)])
    case .sshPrivateKey: payload = .sshPrivateKey(keyText: secret, publicKey: "")
    case .secureNote: payload = .secureNote(content: secret)
    case .totp: payload = .totp(TOTPParameters(secret: Data("12345678901234567890".utf8)), issuer: "", account: "")
    }
    let now = Clock.nowMillis()
    return VaultRecord(id: try .random(), title: title, payload: payload, createdAt: now, updatedAt: now,
                       originVault: vault)
}

func assertThrows<T>(_ expression: @autoclosure () throws -> T, _ message: String = "",
                     file: StaticString = #filePath, line: UInt = #line,
                     _ check: ((VaultError) -> Bool)? = nil) {
    do {
        _ = try expression()
        XCTFail("expected an error. \(message)", file: file, line: line)
    } catch let e as VaultError {
        if let check, !check(e) { XCTFail("unexpected error \(e). \(message)", file: file, line: line) }
    } catch {
        XCTFail("unexpected non-vault error \(error). \(message)", file: file, line: line)
    }
}

/// Deterministic PRNG for reproducible fuzzing (SplitMix64).
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class FailingWrite: WriteFaultInjector {
    let step: WriteStep
    init(_ step: WriteStep) { self.step = step }
    func check(_ s: WriteStep) throws {
        if s == step { throw VaultError.writeFailed("injected fault at \(s)") }
    }
}
