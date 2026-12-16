import XCTest
@testable import SecretVaultCore

final class BackupFormatTests: XCTestCase {
    let phrase = try! RecoveryPhrase(parsing: "abacus zoom staple ladder violin nephew")
    let testOptions = BackupOpenOptions(allowTestProfiles: true)

    func snapshot(_ n: Int = 3) throws -> BackupSnapshot {
        let vault = try VaultID.random()
        return BackupSnapshot(sourceVault: vault, exportedAt: 1_000, vaultRevision: 4,
                              records: try (0..<n).map { try makeRecord(SecretKind.allCases[$0 % 6], title: "R\($0)", vault: vault) })
    }

    func testRoundTrip() throws {
        let s = try snapshot()
        let data = try BackupFormat.seal(s, phrase: phrase, profile: .testOnlyFast)
        XCTAssertEqual(try BackupFormat.open(data, phrase: phrase, options: testOptions), s)
        XCTAssertEqual(Array(data.prefix(8)), Array("SVBAK001".utf8))
        XCTAssertEqual(try BackupFormat.preflight(data, options: testOptions).ciphertextLength,
                       UInt64(data.count - 68))
    }

    func testPhraseInputIsCaseAndSpacingInsensitive() throws {
        let data = try BackupFormat.seal(try snapshot(1), phrase: phrase, profile: .testOnlyFast)
        let typed = try RecoveryPhrase(parsing: "  ABACUS zoom\nStaple   ladder violin nephew ")
        XCTAssertNoThrow(try BackupFormat.open(data, phrase: typed, options: testOptions))
    }

    // BACKUP-02: wrong phrase or modified file → no plaintext, clear error.
    func testWrongPhraseAndTampering() throws {
        let data = try BackupFormat.seal(try snapshot(), phrase: phrase, profile: .testOnlyFast)
        let other = try RecoveryPhrase(parsing: "abacus zoom staple ladder violin zoom")
        assertThrows(try BackupFormat.open(data, phrase: other, options: testOptions)) { $0 == .wrongRecoveryPhrase }
        for i in stride(from: 0, to: data.count, by: 1) {
            var bad = data
            bad[i] ^= 0x80
            assertThrows(try BackupFormat.open(bad, phrase: phrase, options: testOptions), "byte \(i)")
        }
    }

    // BACKUP-03: unsupported versions, unknown/oversized KDF profiles, bad lengths fail in preflight.
    func testPreflightRejectsBeforeKeyDerivation() throws {
        let data = try BackupFormat.seal(try snapshot(1), phrase: phrase, profile: .standardV1)
        func patched(_ offset: Int, _ bytes: [UInt8]) -> Data {
            var d = data
            for (i, b) in bytes.enumerated() { d[offset + i] = b }
            return d
        }
        let start = Date()
        assertThrows(try BackupFormat.preflight(patched(8, [0, 2]))) { if case .unsupportedVersion = $0 { return true }; return false }
        assertThrows(try BackupFormat.preflight(patched(10, [0xFF, 0xFF]))) { if case .unsafeParameters = $0 { return true }; return false }
        assertThrows(try BackupFormat.preflight(patched(10, [0x7F, 0x01]))) { if case .unsafeParameters = $0 { return true }; return false }
        assertThrows(try BackupFormat.preflight(patched(12, [0, 9]))) { if case .unsafeParameters = $0 { return true }; return false }
        assertThrows(try BackupFormat.preflight(patched(14, [0, 1]))) { if case .unsafeParameters = $0 { return true }; return false }
        assertThrows(try BackupFormat.preflight(patched(44, [0x7F, 0, 0, 0, 0, 0, 0, 0])))
        assertThrows(try BackupFormat.preflight(data + Data([0])))
        assertThrows(try BackupFormat.preflight(data.prefix(60)))
        assertThrows(try BackupFormat.preflight(Data(count: BackupFormat.maxFileBytes + 1))) {
            if case .resourceLimitExceeded = $0 { return true }; return false
        }
        // All rejections happen without Argon2id (which takes far longer than this).
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        // The same rejections apply to open(), which must not reach key derivation either.
        assertThrows(try BackupFormat.open(patched(8, [0, 2]), phrase: phrase)) { if case .unsupportedVersion = $0 { return true }; return false }
    }

    func testTestProfileRejectedByDefault() throws {
        let data = try BackupFormat.seal(try snapshot(1), phrase: phrase, profile: .testOnlyFast)
        assertThrows(try BackupFormat.open(data, phrase: phrase)) { if case .unsafeParameters = $0 { return true }; return false }
    }

    /// Fuzz gate (scaled for unit tests; see docs/testing/test-plan.md for the 100,000-input run).
    func testMutatedBackupsNeverCrashOrSucceed() throws {
        let data = try BackupFormat.seal(try snapshot(2), phrase: phrase, profile: .testOnlyFast)
        var rng = SeededRNG(state: 42)
        let iterations = Int(ProcessInfo.processInfo.environment["SV_FUZZ_ITERATIONS"] ?? "") ?? 3_000
        var reachedDecryption = 0
        for _ in 0..<iterations {
            var m = data
            for _ in 0..<Int.random(in: 1...3, using: &rng) {
                switch Int.random(in: 0..<4, using: &rng) {
                case 0: m[Int.random(in: 0..<m.count, using: &rng)] ^= UInt8.random(in: 1...255, using: &rng)
                case 1: m = m.prefix(Int.random(in: 0..<m.count, using: &rng))
                case 2: m.append(UInt8.random(in: 0...255, using: &rng))
                default: if m.count > 1 { m.remove(at: Int.random(in: 0..<m.count, using: &rng)) }
                }
                if m.isEmpty { break }
            }
            if m == data { continue }
            if (try? BackupFormat.preflight(m, options: testOptions)) != nil { reachedDecryption += 1 }
            XCTAssertThrowsError(try BackupFormat.open(m, phrase: phrase, options: testOptions))
        }
        print("SV-FUZZ backup iterations=\(iterations) reachedKeyDerivationAndDecryption=\(reachedDecryption)")
    }

    func testDuplicateRecordIDsRejected() throws {
        let vault = try VaultID.random()
        let r = try makeRecord(vault: vault)
        let snap = BackupSnapshot(sourceVault: vault, exportedAt: 0, vaultRevision: 1, records: [r, r])
        let data = try BackupFormat.seal(snap, phrase: phrase, profile: .testOnlyFast)
        assertThrows(try BackupFormat.open(data, phrase: phrase, options: testOptions)) { $0 == .duplicateRecordID }
    }
}

final class ImportPlannerTests: XCTestCase {
    func testPlanStatusesAndResolutions() throws {
        let vault = try VaultID.random()
        let same = try makeRecord(.password, title: "same", vault: vault)
        var changedLocal = try makeRecord(.password, title: "changed", vault: vault, secret: "local")
        var changedIncoming = changedLocal
        changedIncoming.payload = .password(username: "user", password: "incoming", website: "")
        changedIncoming.revision = 2
        changedLocal.revision = 1
        let brandNew = try makeRecord(.secureNote, title: "new", vault: vault)
        let localOnly = try makeRecord(.apiKey, title: "local only", vault: vault)

        let snap = BackupSnapshot(sourceVault: vault, exportedAt: 0, vaultRevision: 9,
                                  records: [same, changedIncoming, brandNew])
        let local = [same.id: same, changedLocal.id: changedLocal, localOnly.id: localOnly]
        let plan = ImportPlanner.plan(snapshot: snap, local: local)

        XCTAssertEqual(plan.newItems.map(\.id), [brandNew.id])
        XCTAssertEqual(plan.identicalItems.map(\.id), [same.id])
        XCTAssertEqual(plan.conflicts.map(\.id), [changedIncoming.id])
        XCTAssertEqual(plan.localOnlyCount, 1)
        XCTAssertTrue(plan.conflicts[0].hints.contains("Secret content differs"))

        // BACKUP-05: an undecided conflict blocks the whole import.
        assertThrows(try ImportPlanner.changes(for: plan, resolutions: [:])) { $0 == .importConflictUnresolved }

        let keepLocal = try ImportPlanner.changes(for: plan, resolutions: [changedIncoming.id: .keepLocal])
        XCTAssertEqual(keepLocal.map(\.id), [brandNew.id])

        let useImported = try ImportPlanner.changes(for: plan, resolutions: [changedIncoming.id: .useImported])
        let replaced = try XCTUnwrap(useImported.first { $0.id == changedIncoming.id })
        XCTAssertEqual(replaced.payload, changedIncoming.payload)
        XCTAssertEqual(replaced.revision, 3)

        let both = try ImportPlanner.changes(for: plan, resolutions: [changedIncoming.id: .keepBoth])
        let copy = try XCTUnwrap(both.first { $0.title == "changed (imported)" })
        XCTAssertNotEqual(copy.id, changedIncoming.id)
        XCTAssertFalse(both.contains { $0.id == changedLocal.id })
    }

    func testUnicodeNormalisationDifferenceIsAConflictNotIdentical() throws {
        let vault = try VaultID.random()
        let nfc = try makeRecord(.password, title: "x", vault: vault, secret: "caf\u{e9}")
        var nfd = nfc
        nfd.payload = .password(username: "user", password: "cafe\u{301}", website: "")
        XCTAssertEqual(nfc.payload, nfd.payload, "Swift String equality treats these as equal…")
        let plan = ImportPlanner.plan(snapshot: BackupSnapshot(sourceVault: vault, exportedAt: 0, vaultRevision: 1, records: [nfd]),
                                      local: [nfc.id: nfc])
        XCTAssertEqual(plan.conflicts.count, 1, "…but the bytes differ, so the importer must ask")
    }
}

final class StateMachineAndPolicyTests: XCTestCase {
    let allStates: [AuthState] = [.noVault, .locked, .authenticating, .unlocked, .recoveryRequired("x"), .integrityError("x")]
    let allEvents: [AuthEvent] = [.vaultCreated, .unlockRequested, .authSucceeded, .authCancelled, .authFailed,
                                  .bindingInvalidated, .backgrounded, .systemLocked, .idleTimeout, .userLocked,
                                  .integrityFailure("x"), .restoreCompleted, .vaultDestroyed]

    /// AUTH-01/03: the only route to `.unlocked` is `.authenticating` + `.authSucceeded`.
    func testOnlyOneRouteToUnlocked() {
        for s in allStates {
            for e in allEvents {
                var m = AuthStateMachine(initial: s)
                m.handle(e)
                if m.state == .unlocked && s != .unlocked {
                    XCTAssertEqual(s, .authenticating)
                    XCTAssertEqual(e, .authSucceeded)
                }
            }
        }
    }

    /// AUTH-04: every lock trigger leaves `.unlocked`.
    func testLockTriggers() {
        for e in [AuthEvent.backgrounded, .systemLocked, .idleTimeout, .userLocked] {
            var m = AuthStateMachine(initial: .unlocked)
            m.handle(e)
            XCTAssertEqual(m.state, .locked, "\(e)")
        }
    }

    func testCancellationNeverEscalates() {
        var m = AuthStateMachine(initial: .locked)
        m.handle(.unlockRequested)
        m.handle(.authCancelled)
        XCTAssertEqual(m.state, .locked)
        XCTAssertFalse(m.handle(.authSucceeded), "success without a request is ignored")
        XCTAssertEqual(m.state, .locked)
    }

    func testReauthPolicy() {
        let now: Int64 = 1_000_000
        XCTAssertFalse(SensitiveOperation.reveal.requiresFreshAuthorization(lastAuthAt: now - 10_000, now: now, graceSeconds: 30))
        XCTAssertTrue(SensitiveOperation.reveal.requiresFreshAuthorization(lastAuthAt: now - 31_000, now: now, graceSeconds: 30))
        XCTAssertTrue(SensitiveOperation.copy.requiresFreshAuthorization(lastAuthAt: now, now: now, graceSeconds: 0))
        XCTAssertTrue(SensitiveOperation.reveal.requiresFreshAuthorization(lastAuthAt: now + 5_000, now: now, graceSeconds: 30),
                      "clock moved backwards → re-authenticate")
        for op in [SensitiveOperation.export, .destructive, .changeSettings] {
            XCTAssertTrue(op.requiresFreshAuthorization(lastAuthAt: now, now: now, graceSeconds: 300))
        }
    }
}

final class RecoveryPhraseTests: XCTestCase {
    func testWordlistIntegrity() {
        XCTAssertEqual(Wordlist.words.count, 7_776)
        XCTAssertEqual(Wordlist.words.first, "abacus")
        XCTAssertEqual(Wordlist.words.last, "zoom")
        XCTAssertEqual(RecoveryPhrase.entropyBits, 77.5, accuracy: 0.1)
    }

    func testGenerationAndParsing() throws {
        var seen = Set<String>()
        for _ in 0..<200 {
            let p = try RecoveryPhrase.generate()
            XCTAssertEqual(p.words.count, 6)
            XCTAssertEqual(try RecoveryPhrase(parsing: p.canonical.uppercased()), p)
            seen.insert(p.canonical)
        }
        XCTAssertEqual(seen.count, 200)
        assertThrows(try RecoveryPhrase(parsing: "abacus zoom staple ladder violin"))
        assertThrows(try RecoveryPhrase(parsing: "abacus zoom staple ladder violin notaword"))
        let positions = try RecoveryPhrase.verificationPositions()
        XCTAssertEqual(positions.count, 3)
        XCTAssertTrue(positions.allSatisfy { (1...6).contains($0) })
    }
}

/// Interoperability with the independent Python implementation (tools/reference).
final class FixtureInteropTests: XCTestCase {
    func testOpensReferenceBackupWithProductionProfile() throws {
        let snap = try BackupFormat.open(try Fixture.data("backup-v1-standard.svbackup"), phrase: Fixture.phrase)
        try checkSnapshot(snap)
    }

    func testOpensReferenceBackupWithTestProfile() throws {
        let snap = try BackupFormat.open(try Fixture.data("backup-v1-testprofile.svbackup"), phrase: Fixture.phrase,
                                         options: BackupOpenOptions(allowTestProfiles: true))
        try checkSnapshot(snap)
    }

    func testOpensReferenceLocalVault() throws {
        let dir = temporaryDirectory()
        let url = dir.appendingPathComponent("vault.svdb")
        try Fixture.data("local-v1.svdb").write(to: url)
        let v = try LocalVault.open(at: url, key: .init(data: Fixture.hex("vrk")))
        XCTAssertEqual(v.vaultID.bytes, Fixture.hex("vaultID"))
        XCTAssertEqual(v.records.count, Fixture.expected["recordCount"] as? Int)
        XCTAssertEqual(v.manifest.revision, 7)
        XCTAssertTrue(v.phraseMatches(Fixture.phrase))
        try checkRecords(Array(v.records.values))
    }

    private func checkSnapshot(_ snap: BackupSnapshot) throws {
        XCTAssertEqual(snap.sourceVault.bytes, Fixture.hex("vaultID"))
        XCTAssertEqual(snap.vaultRevision, 7)
        XCTAssertEqual(snap.exportedAt, (Fixture.expected["exportedAt"] as! NSNumber).int64Value)
        try checkRecords(snap.records)
    }

    private func checkRecords(_ records: [VaultRecord]) throws {
        func record(_ key: String) throws -> VaultRecord {
            let id = try RecordID(bytes: Fixture.hex(key))
            return try XCTUnwrap(records.first { $0.id == id })
        }
        XCTAssertEqual(records.count, 6)
        XCTAssertEqual(records.filter(\.isTrashed).count, 1)

        guard case let .password(_, pw, _) = try record("passwordRecordID").payload else { return XCTFail() }
        XCTAssertEqual(Data(pw.utf8), Fixture.hex("passwordUTF8Hex"), "password bytes preserved")
        XCTAssertEqual(Data(try record("nfdTitleRecordID").title.utf8), Fixture.hex("nfdTitleUTF8Hex"), "NFD title preserved")
        guard case let .sshPrivateKey(key, _) = try record("sshRecordID").payload else { return XCTFail() }
        XCTAssertEqual(Data(key.utf8), Fixture.hex("sshKeyUTF8Hex"), "SSH key preserved incl. final newline")
        guard case let .totp(params, _, _) = try record("totpRecordID").payload else { return XCTFail() }
        XCTAssertEqual(try TOTP.code(params, unixTime: 59), "94287082", "RFC 6238 vector from imported seed")
    }
}
