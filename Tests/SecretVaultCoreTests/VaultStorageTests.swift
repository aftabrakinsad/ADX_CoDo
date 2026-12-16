import CryptoKit
import XCTest
@testable import SecretVaultCore

/// Records, SV-LOCAL-1 storage, crash consistency, plaintext leakage.
final class RecordTests: XCTestCase {
    // PLATFORM-05 / SEC-12: values round-trip byte-for-byte.
    func testByteExactRoundTrip() throws {
        let vault = try VaultID.random()
        let weird = ["  leading and trailing  ", "tab\there", "e\u{301} vs \u{e9}", "\u{FEFF}bom", "line1\r\nline2\n", "🗝️"]
        for w in weird {
            var r = try makeRecord(.password, vault: vault, secret: w)
            r.notes = w
            let back = try RecordCodec.decodeBytes(RecordCodec.encodeBytes(r))
            guard case let .password(_, pw, _) = back.payload else { return XCTFail() }
            XCTAssertEqual(Data(pw.utf8), Data(w.utf8))
            XCTAssertEqual(Data(back.notes.utf8), Data(w.utf8))
        }
    }

    func testEveryKindRoundTrips() throws {
        let vault = try VaultID.random()
        for kind in SecretKind.allCases {
            let r = try makeRecord(kind, vault: vault)
            XCTAssertEqual(try RecordCodec.decodeBytes(RecordCodec.encodeBytes(r)), r, kind.rawValue)
        }
    }

    func testValidationRejectsInvalidRecords() throws {
        let vault = try VaultID.random()
        var r = try makeRecord(.password, vault: vault)
        r.title = "   "
        assertThrows(try RecordValidator.validate(r))
        r.title = "ok"; r.tags = ["a", "a"]
        assertThrows(try RecordValidator.validate(r))
        r.tags = ["multi\nline"]
        assertThrows(try RecordValidator.validate(r))
        r.tags = []; r.payload = .password(username: "", password: "", website: "")
        assertThrows(try RecordValidator.validate(r))
        r.payload = .recoveryCodes(codes: [])
        assertThrows(try RecordValidator.validate(r))
        r.payload = .recoveryCodes(codes: [RecoveryCode(id: try .random(), value: "two\nlines")])
        assertThrows(try RecordValidator.validate(r))
        r.payload = .password(username: "", password: String(repeating: "x", count: RecordLimits.maxSecretBytes + 1), website: "")
        assertThrows(try RecordValidator.validate(r))
    }

    func testUnknownFieldsAndVersionsRejected() throws {
        let r = try makeRecord(.secureNote, vault: .random())
        guard case .map(var m) = RecordCodec.encode(r) else { return XCTFail() }
        m["surprise"] = .text("x")
        assertThrows(try RecordCodec.decode(.map(m)))
        m["surprise"] = nil
        m["v"] = .unsigned(2)
        assertThrows(try RecordCodec.decode(.map(m))) { if case .unsupportedVersion = $0 { return true } else { return false } }
        m["v"] = .unsigned(1); m["kind"] = .text("credit_card")
        assertThrows(try RecordCodec.decode(.map(m)))
    }

    func testUnusualValuesProduceWarningsNotErrors() throws {
        var r = try makeRecord(.sshPrivateKey, vault: .random(), secret: "not a pem key")
        XCTAssertNoThrow(try RecordValidator.validate(r))
        XCTAssertFalse(RecordValidator.warnings(r).isEmpty)
        r.payload = .password(username: "", password: " spaced ", website: "")
        XCTAssertNoThrow(try RecordValidator.validate(r))
        XCTAssertFalse(RecordValidator.warnings(r).isEmpty)
    }
}

final class LocalVaultTests: XCTestCase {
    var dir: URL!
    var url: URL { dir.appendingPathComponent("vault.svdb") }
    let phrase = try! RecoveryPhrase(parsing: "abacus zoom staple ladder violin nephew")

    override func setUp() { dir = temporaryDirectory() }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testCreateCommitReopen() throws {
        let key = randomKey()
        let v = try LocalVault.create(at: url, vaultID: .random(), key: key, keyGeneration: 1, phrase: phrase)
        let a = try makeRecord(.password, title: "A", vault: v.vaultID)
        let b = try makeRecord(.totp, title: "B", vault: v.vaultID)
        try v.commit(upserts: [a, b])
        let reopened = try LocalVault.open(at: url, key: key)
        XCTAssertEqual(reopened.records, v.records)
        XCTAssertEqual(reopened.manifest, v.manifest)
        XCTAssertEqual(reopened.manifest.revision, 1)
        XCTAssertTrue(reopened.phraseMatches(phrase))
        XCTAssertFalse(reopened.phraseMatches(try RecoveryPhrase(parsing: "zoom zoom zoom zoom zoom zoom")))
    }

    func testSettingsChangeDoesNotBumpContentRevision() throws {
        let v = try LocalVault.create(at: url, vaultID: .random(), key: randomKey(), keyGeneration: 1, phrase: phrase)
        try v.commit(upserts: [try makeRecord(vault: v.vaultID)])
        XCTAssertEqual(v.manifest.revision, 1)
        try v.updateManifest { $0.settings.idleTimeoutSeconds = 120 }
        XCTAssertEqual(v.manifest.revision, 1)
    }

    func testWrongKeyFailsClosed() throws {
        _ = try LocalVault.create(at: url, vaultID: .random(), key: randomKey(), keyGeneration: 1, phrase: phrase)
        assertThrows(try LocalVault.open(at: url, key: randomKey())) {
            if case .integrityFailure = $0 { return true } else { return false }
        }
    }

    // CRYPTO-03 / CRYPTO-05 / SEC-02: flipping any single byte of the file is detected.
    func testEveryByteTamperIsDetected() throws {
        let key = randomKey()
        let v = try LocalVault.create(at: url, vaultID: .random(), key: key, keyGeneration: 1, phrase: phrase)
        try v.commit(upserts: [try makeRecord(.password, title: "A", vault: v.vaultID),
                               try makeRecord(.secureNote, title: "B", vault: v.vaultID)])
        let original = try Data(contentsOf: url)
        for i in 0..<original.count {
            var bad = original
            bad[i] ^= 0x01
            assertThrows(try LocalVault.parse(bad, url: url, key: key), "byte \(i) not detected")
        }
        assertThrows(try LocalVault.parse(original + Data([0]), url: url, key: key), "trailing byte")
        assertThrows(try LocalVault.parse(original.dropLast(), url: url, key: key), "truncation")
    }

    // CRYPTO-05: swapping in an older, validly-encrypted copy of one record is detected.
    func testRecordSubstitutionAndRemovalDetected() throws {
        let key = randomKey()
        let v = try LocalVault.create(at: url, vaultID: .random(), key: key, keyGeneration: 1, phrase: phrase)
        var a = try makeRecord(.password, title: "A", vault: v.vaultID, secret: "old")
        try v.commit(upserts: [a])
        let oldFile = try Data(contentsOf: url)
        a.payload = .password(username: "user", password: "new", website: "")
        try v.commit(upserts: [a])
        let newFile = try Data(contentsOf: url)

        // Splice the old record envelope into the new file (same length layout).
        let headerAndManifestNew = try layout(newFile)
        let headerAndManifestOld = try layout(oldFile)
        var spliced = newFile.prefix(headerAndManifestNew)
        spliced.append(oldFile.suffix(from: headerAndManifestOld))
        assertThrows(try LocalVault.parse(Data(spliced), url: url, key: key)) {
            if case .integrityFailure = $0 { return true } else { return false }
        }

        // Remove the only record (count 0) while keeping the new manifest.
        var removed = newFile.prefix(headerAndManifestNew)
        removed.append(contentsOf: [0, 0, 0, 0])
        assertThrows(try LocalVault.parse(Data(removed), url: url, key: key))
    }

    /// Offset where the record count begins (after header + manifest envelope).
    private func layout(_ file: Data) throws -> Int {
        var r = ByteReader(file)
        _ = try LocalHeader.parse(&r)
        _ = try r.read(12)
        let len = Int(try r.readUInt32())
        _ = try r.read(len + 16)
        return r.offset
    }

    func testNewerFormatRejectedWithoutModification() throws {
        _ = try LocalVault.create(at: url, vaultID: .random(), key: randomKey(), keyGeneration: 1, phrase: phrase)
        var data = try Data(contentsOf: url)
        data[9] = 2   // version field low byte
        try data.write(to: url)
        assertThrows(try LocalVault.open(at: url, key: randomKey())) {
            if case .unsupportedVersion = $0 { return true } else { return false }
        }
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    // BACKUP-04 (local half): a failure at any step leaves the old or the new vault, never a broken one.
    func testCrashConsistencyAtEveryWriteStep() throws {
        for step in WriteStep.allCases {
            let key = randomKey()
            let file = dir.appendingPathComponent("v-\(step).svdb")
            let v = try LocalVault.create(at: file, vaultID: .random(), key: key, keyGeneration: 1, phrase: phrase)
            let first = try makeRecord(.password, title: "first", vault: v.vaultID)
            try v.commit(upserts: [first])
            let before = try LocalVault.open(at: file, key: key).records

            v.faults = FailingWrite(step)
            let second = try makeRecord(.password, title: "second", vault: v.vaultID)
            XCTAssertThrowsError(try v.commit(upserts: [second]), "\(step)")
            let after = try LocalVault.open(at: file, key: key).records
            if step == .afterRename {
                XCTAssertEqual(after.count, 2, "\(step): new state fully committed")
            } else {
                XCTAssertEqual(after, before, "\(step): old state intact")
                XCTAssertEqual(v.records, before, "\(step): memory unchanged on failure")
            }
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".tmp-") }
            XCTAssertTrue(leftovers.isEmpty, "\(step): temp files left \(leftovers)")
        }
    }

    // CRYPTO-06 / SEC-01: synthetic markers never appear in plaintext on disk.
    func testNoPlaintextOnDisk() throws {
        let key = randomKey()
        let marker = "SYNTHETIC-MARKER-7f3a9c"
        let v = try LocalVault.create(at: url, vaultID: .random(), key: key, keyGeneration: 1, phrase: phrase)
        var r = try makeRecord(.password, title: "\(marker)-title", vault: v.vaultID, secret: "\(marker)-secret")
        r.tags = ["\(marker)-tag"]
        r.notes = "\(marker)-notes"
        try v.commit(upserts: [r])
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            let bytes = try Data(contentsOf: dir.appendingPathComponent(name))
            XCTAssertNil(bytes.range(of: Data(marker.utf8)), "plaintext marker found in \(name)")
            XCTAssertNil(bytes.range(of: Data(marker.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })))
        }
    }

    func testFilePermissionsAreOwnerOnly() throws {
        _ = try LocalVault.create(at: url, vaultID: .random(), key: randomKey(), keyGeneration: 1, phrase: phrase)
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! NSNumber
        XCTAssertEqual(perms.intValue & 0o077, 0)
    }

    func testKeyRotationReencryptsEverything() throws {
        let oldKey = randomKey()
        let v = try LocalVault.create(at: url, vaultID: .random(), key: oldKey, keyGeneration: 1, phrase: phrase)
        try v.commit(upserts: [try makeRecord(vault: v.vaultID)])
        let newKey = randomKey()
        let rotated = try v.rekeyed(to: newKey, newGeneration: 2)
        XCTAssertEqual(rotated.header.keyGeneration, 2)
        XCTAssertEqual(try LocalVault.open(at: url, key: newKey).records, v.records)
        assertThrows(try LocalVault.open(at: url, key: oldKey))
        XCTAssertTrue(rotated.phraseMatches(phrase), "recovery phrase still recognised after rotation")
    }
}
