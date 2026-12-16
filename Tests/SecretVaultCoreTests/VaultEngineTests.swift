import CryptoKit
import XCTest
@testable import SecretVaultCore

/// End-to-end behaviour of the engine with a simulated key store.
final class VaultEngineTests: XCTestCase {
    var dir: URL!
    var keys: InMemoryKeyStore!
    var engine: VaultEngine!
    let phrase = try! RecoveryPhrase(parsing: "abacus zoom staple ladder violin nephew")
    var clock: Int64 = 1_800_000_000_000

    override func setUp() {
        dir = temporaryDirectory()
        keys = InMemoryKeyStore()
        engine = makeEngine()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func makeEngine() -> VaultEngine {
        let e = VaultEngine(directory: dir, keyStore: keys)
        e.backupProfile = .testOnlyFast
        e.rebindProfile = .testOnlyFast
        e.backupOpenOptions = BackupOpenOptions(allowTestProfiles: true)
        e.now = { [unowned self] in self.clock }
        return e
    }

    func createAndUnlock() throws {
        try engine.createVault(phrase: phrase)
        XCTAssertEqual(engine.state, .locked)
        try engine.unlock()
        XCTAssertEqual(engine.state, .unlocked)
    }

    func add(_ title: String, _ kind: SecretKind = .password) throws -> VaultRecord {
        var r = try engine.makeNewRecord(kind: kind, title: title)
        switch kind {
        case .password: r.payload = .password(username: "u", password: "p-\(title)", website: "")
        case .secureNote: r.payload = .secureNote(content: "note \(title)")
        default: r = try makeRecord(kind, title: title, vault: r.originVault)
        }
        try engine.save(r)
        return try engine.record(r.id)
    }

    func testCreateUnlockLockRelock() throws {
        try createAndUnlock()
        _ = try add("GitHub")
        engine.lock(.backgrounded)
        XCTAssertEqual(engine.state, .locked)
        assertThrows(try engine.search()) { $0 == .locked }

        let fresh = makeEngine()
        XCTAssertEqual(fresh.state, .locked)
        try fresh.unlock()
        XCTAssertEqual(try fresh.search().map(\.title), ["GitHub"])
    }

    // AUTH-01: cancelled or failed authentication never grants access.
    func testCancelAndFailureFailClosed() throws {
        try engine.createVault(phrase: phrase)
        for b in [InMemoryKeyStore.Behaviour.cancel, .fail, .lockout] {
            keys.behaviour = b
            XCTAssertThrowsError(try engine.unlock())
            XCTAssertEqual(engine.state, .locked, "\(b)")
            assertThrows(try engine.search()) { $0 == .locked }
        }
    }

    // AUTH-02: enrollment change → recovery required, then restore from backup works.
    func testBindingInvalidationLeadsToRecovery() throws {
        try createAndUnlock()
        let item = try add("Bank")
        try engine.authorize(.export, reason: "test")
        let backup = try engine.makeBackup(phrase: phrase)
        engine.lock()

        keys.behaviour = .invalidated
        assertThrows(try engine.unlock()) { $0 == .keyNotFound }
        guard case .recoveryRequired = engine.state else { return XCTFail("\(engine.state)") }

        keys.behaviour = .succeed
        try engine.restoreFromBackup(backup.data, phrase: phrase)
        XCTAssertEqual(engine.state, .locked)
        try engine.unlock()
        XCTAssertEqual(try engine.record(item.id).title, "Bank")
        XCTAssertFalse(engine.manifest!.hasUnbackedChanges, "restored content equals the backup")
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("vault-replaced-") }
        XCTAssertEqual(aside.count, 1, "old vault kept, not deleted")
    }

    // AUTH-05: sensitive operations re-query the key store outside the grace window.
    func testReauthorizationUsesKeyStore() throws {
        try createAndUnlock()
        let before = keys.loadCount
        try engine.authorize(.reveal, reason: "r")
        XCTAssertEqual(keys.loadCount, before, "within grace window")
        clock += 31_000
        try engine.authorize(.reveal, reason: "r")
        XCTAssertEqual(keys.loadCount, before + 1)
        try engine.authorize(.export, reason: "e")
        XCTAssertEqual(keys.loadCount, before + 2, "export always re-authenticates")
        keys.behaviour = .cancel
        assertThrows(try engine.authorize(.destructive, reason: "d")) { $0 == .authorizationCancelled }
    }

    // BACKUP-06 / SEC-05: freshness tracking and export confirmation.
    func testBackupFreshness() throws {
        try createAndUnlock()
        XCTAssertTrue(engine.manifest!.hasUnbackedChanges)
        _ = try add("One")
        let b = try engine.makeBackup(phrase: phrase)
        XCTAssertTrue(engine.manifest!.hasUnbackedChanges, "producing bytes is not a completed export")
        try engine.confirmBackupWritten(b.data, phrase: phrase, revision: b.revision)
        XCTAssertFalse(engine.manifest!.hasUnbackedChanges)

        var s = engine.settings!
        s.idleTimeoutSeconds = 120
        try engine.updateSettings(s)
        XCTAssertFalse(engine.manifest!.hasUnbackedChanges, "settings are not backed-up content")

        _ = try add("Two")
        XCTAssertTrue(engine.manifest!.hasUnbackedChanges)
        // A stale backup cannot be confirmed as current.
        assertThrows(try engine.confirmBackupWritten(b.data, phrase: phrase, revision: engine.manifest!.revision))
    }

    func testExportRequiresThisVaultsPhrase() throws {
        try createAndUnlock()
        let other = try RecoveryPhrase(parsing: "zoom zoom zoom zoom zoom zoom")
        assertThrows(try engine.makeBackup(phrase: other)) { $0 == .recoveryPhraseMismatch }
    }

    func testImportMergeIsAtomicAndVerified() throws {
        try createAndUnlock()
        let shared = try add("Shared")
        let b = try engine.makeBackup(phrase: phrase)

        var edited = shared
        edited.payload = .password(username: "u", password: "changed-here", website: "")
        try engine.authorizeEdit(edited.id, reason: "test")
        try engine.save(edited)
        _ = try add("Only here")

        let plan = try engine.planImport(b.data, phrase: phrase)
        XCTAssertEqual(plan.conflicts.count, 1)
        XCTAssertEqual(plan.localOnlyCount, 1)
        assertThrows(try engine.applyImport(plan, resolutions: [:])) { $0 == .importConflictUnresolved }
        XCTAssertEqual(try engine.search().count, 2, "nothing changed after refused import")

        XCTAssertEqual(try engine.applyImport(plan, resolutions: [shared.id: .keepBoth]), 1)
        XCTAssertEqual(Set(try engine.search().map(\.title)), ["Shared", "Shared (imported)", "Only here"])
        XCTAssertTrue(engine.manifest!.events.contains { $0.type == "import" })
    }

    func testTrashLifecycleAndExpiry() throws {
        try createAndUnlock()
        let a = try add("A")
        let b = try add("B")
        try engine.moveToTrash(a.id)
        XCTAssertEqual(try engine.search().map(\.title), ["B"])
        XCTAssertEqual(try engine.search(trashed: true).map(\.title), ["A"])
        try engine.restoreFromTrash(a.id)
        XCTAssertEqual(try engine.search().count, 2)

        try engine.moveToTrash(a.id)
        try engine.purge([b.id])   // not in trash → ignored
        XCTAssertNoThrow(try engine.record(b.id))
        clock += 31 * 86_400_000
        try engine.purgeExpiredTrash()
        assertThrows(try engine.record(a.id)) { $0 == .recordNotFound }
    }

    func testEveryEditNeedsAFreshBiometricCheck() throws {
        try createAndUnlock()
        let a = try add("A")
        let b = try add("B")
        var ea = a; ea.title = "A2"
        var eb = b; eb.title = "B2"

        // No check → refused, nothing written.
        XCTAssertTrue(engine.needsEditAuthorization(a.id))
        XCTAssertFalse(engine.needsEditAuthorization(try engine.makeNewRecord(kind: .password).id), "new items need no check")
        assertThrows(try engine.save(ea)) { $0 == .authorizationRequired }
        XCTAssertEqual(try engine.record(a.id).title, "A")

        // A grant is for one item only…
        try engine.authorizeEdit(a.id, reason: "test")
        assertThrows(try engine.save(eb)) { $0 == .authorizationRequired }
        // …and is used up by one save.
        try engine.save(ea)
        XCTAssertEqual(try engine.record(a.id).title, "A2")
        ea.title = "A3"
        assertThrows(try engine.save(ea)) { $0 == .authorizationRequired }

        // The reveal/copy grace window doesn't cover edits: each one prompts again.
        let before = keys.loadCount
        try engine.authorizeEdit(a.id, reason: "test")
        try engine.authorizeEdit(a.id, reason: "test")
        XCTAssertEqual(keys.loadCount, before + 2)

        // Grants expire, and locking drops them.
        clock += VaultEngine.editGrantLifetimeMs + 1
        assertThrows(try engine.save(ea)) { $0 == .authorizationRequired }
        try engine.authorizeEdit(b.id, reason: "test")
        engine.lock()
        try engine.unlock()
        assertThrows(try engine.save(eb)) { $0 == .authorizationRequired }

        // A cancelled check grants nothing.
        keys.behaviour = .cancel
        assertThrows(try engine.authorizeEdit(b.id, reason: "test")) { $0 == .authorizationCancelled }
        keys.behaviour = .succeed
        assertThrows(try engine.save(eb)) { $0 == .authorizationRequired }

        // New items don't need a check; closing the editor drops an unused grant.
        _ = try add("C")
        try engine.authorizeEdit(b.id, reason: "test")
        engine.endEdit()
        assertThrows(try engine.save(eb)) { $0 == .authorizationRequired }
    }

    func testDiagnosticsAlwaysNeedAFreshBiometricCheck() throws {
        try createAndUnlock()
        let before = keys.loadCount
        try engine.authorize(.viewDiagnostics, reason: "test")
        try engine.authorize(.viewDiagnostics, reason: "test")   // no grace window
        XCTAssertEqual(keys.loadCount, before + 2)
        try engine.authorize(.developerTools, reason: "test")
        try engine.authorize(.developerTools, reason: "test")
        XCTAssertEqual(keys.loadCount, before + 4)
        keys.behaviour = .cancel
        assertThrows(try engine.authorize(.viewDiagnostics, reason: "test")) { $0 == .authorizationCancelled }
    }

    func testDeletingAlwaysNeedsAFreshBiometricCheck() throws {
        try createAndUnlock()
        let a = try add("A")
        keys.behaviour = .cancel
        assertThrows(try engine.moveToTrash(a.id)) { $0 == .authorizationCancelled }
        XCTAssertFalse(try engine.record(a.id).isTrashed, "cancelled check → item stays")
        keys.behaviour = .succeed
        let before = keys.loadCount
        try engine.moveToTrash(a.id)
        XCTAssertTrue(try engine.record(a.id).isTrashed)
        XCTAssertEqual(keys.loadCount, before + 1)
        try engine.restoreFromTrash(a.id)   // restoring isn't a delete: no prompt
        XCTAssertEqual(keys.loadCount, before + 1)
    }

    // MARK: Fingerprint-change re-link (ADR-021)

    /// Simulates adding a fingerprint: the Keychain item becomes unusable and the enrollment changes.
    func changeFingerprints() {
        keys.behaviour = .invalidated
        keys.biometryState = Data(repeating: 0xBB, count: 32)
    }

    func testNewVaultsCanBeRelinkedWithThePhraseAfterAFingerprintChange() throws {
        keys.biometryState = Data(repeating: 0xAA, count: 32)
        try createAndUnlock()
        let a = try add("Kept")
        XCTAssertTrue(engine.rebindEnabled)
        engine.lock()
        XCTAssertEqual(engine.rebindStatus(), .available(fingerprintsChanged: false))

        changeFingerprints()
        assertThrows(try engine.unlock()) { $0 == .keyNotFound }
        guard case .recoveryRequired = engine.state else { return XCTFail("expected recovery") }
        XCTAssertEqual(engine.rebindStatus(), .available(fingerprintsChanged: true))

        // Wrong phrase: refused, nothing changes.
        let wrong = try RecoveryPhrase(parsing: "zoom zoom zoom zoom zoom zoom")
        assertThrows(try engine.rebindWithPhrase(wrong)) { $0 == .wrongRecoveryPhrase }
        guard case .recoveryRequired = engine.state else { return XCTFail("still in recovery") }

        // Right phrase: re-linked under a new key generation, then a normal unlock works.
        let genBefore = try LocalHeader.read(from: engine.vaultURL).keyGeneration
        keys.behaviour = .succeed
        try engine.rebindWithPhrase(phrase)
        XCTAssertEqual(engine.state, .locked)
        XCTAssertEqual(try LocalHeader.read(from: engine.vaultURL).keyGeneration, genBefore + 1)
        try engine.unlock()
        XCTAssertEqual(try engine.record(a.id).title, "Kept", "nothing lost")
        let types = engine.manifest!.events.map(\.type)
        XCTAssertTrue(types.contains("fingerprint-change-noticed"))
        XCTAssertTrue(types.contains("fingerprint-change-confirmed"))
        XCTAssertEqual(engine.rebindStatus(), .available(fingerprintsChanged: false), "linked to the new enrollment")
    }

    func testWrongPhrasesAreSlowedDown() throws {
        try createAndUnlock()
        engine.lock()
        changeFingerprints()
        assertThrows(try engine.unlock()) { $0 == .keyNotFound }
        let wrong = try RecoveryPhrase(parsing: "zoom zoom zoom zoom zoom zoom")
        for _ in 0..<RebindThrottle.freeAttempts {
            assertThrows(try engine.rebindWithPhrase(wrong)) { $0 == .wrongRecoveryPhrase }
        }
        // Now even the right phrase has to wait.
        assertThrows(try engine.rebindWithPhrase(phrase)) { $0 == .tryAgainLater(seconds: 30) }
        clock += 31_000
        keys.behaviour = .succeed
        try engine.rebindWithPhrase(phrase)
        XCTAssertEqual(engine.state, .locked)
        XCTAssertEqual(RebindThrottle.delaySeconds(afterFailures: 4), 60)
        XCTAssertEqual(RebindThrottle.delaySeconds(afterFailures: 50), 3_600)
    }

    func testKeyRotationKeepsTheRelinkWorking() throws {
        try createAndUnlock()
        _ = try add("A")
        try engine.rotateKey()
        try engine.rotateKey()
        engine.lock()
        changeFingerprints()
        assertThrows(try engine.unlock()) { $0 == .keyNotFound }
        keys.behaviour = .succeed
        try engine.rebindWithPhrase(phrase)   // phrase wrap survived two rotations
        try engine.unlock()
        XCTAssertEqual(try engine.search().count, 1)
    }

    func testOlderVaultsTurnTheRelinkOnWithTheirOwnPhrase() throws {
        // A vault written before ADR-021 has no re-link section.
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let vid = try VaultID.random()
        let raw = try SecureRandom.bytes(32)
        try keys.storeNewKey(raw, vaultID: vid, generation: 1)
        _ = try LocalVault.create(at: engine.vaultURL, vaultID: vid, key: SymmetricKey(data: raw),
                                  keyGeneration: 1, phrase: phrase)
        engine = makeEngine()
        XCTAssertEqual(engine.rebindStatus(), .unavailable)
        try engine.unlock()
        XCTAssertFalse(engine.rebindEnabled)
        let other = try RecoveryPhrase(parsing: "zoom zoom zoom zoom zoom zoom")
        assertThrows(try engine.enableRebind(phrase: other)) { $0 == .recoveryPhraseMismatch }
        try engine.enableRebind(phrase: phrase)
        XCTAssertTrue(engine.rebindEnabled)
        XCTAssertTrue(try LocalHeader.read(from: engine.vaultURL).hasRebind)
        XCTAssertTrue(engine.manifest!.events.map(\.type).contains("fingerprint-recovery-on"))
        engine.lock()
        changeFingerprints()
        assertThrows(try engine.unlock()) { $0 == .keyNotFound }
        keys.behaviour = .succeed
        try engine.rebindWithPhrase(phrase)
        try engine.unlock()
    }

    func testTamperedRelinkSectionIsAnIntegrityError() throws {
        try createAndUnlock()
        engine.lock()
        var data = try Data(contentsOf: engine.vaultURL)
        // Flip a byte inside the key wrap (after header 32 + profile 2 + salt 16 + phraseWrap 60 + bioLen 1 + bio).
        let bioLen = Int(data[32 + 2 + 16 + 60])
        data[32 + 2 + 16 + 60 + 1 + bioLen + 20] ^= 0x01
        try data.write(to: engine.vaultURL)
        assertThrows(try engine.unlock()) { if case .integrityFailure = $0 { return true } else { return false } }
        // Removing the section (clearing the flag) is caught too: the header is part of every AAD.
        try createFreshAndClearFlag()
    }

    private func createFreshAndClearFlag() throws {
        try? FileManager.default.removeItem(at: dir)
        keys = InMemoryKeyStore()
        engine = makeEngine()
        try createAndUnlock()
        engine.lock()
        var data = try Data(contentsOf: engine.vaultURL)
        data[13] &= ~0x01   // flags low byte
        try data.write(to: engine.vaultURL)
        assertThrows(try engine.unlock()) { _ in true }
        XCTAssertNotEqual(engine.state, .unlocked)
    }

    func testSearchCoversMetadataNotSecrets() throws {
        try createAndUnlock()
        var r = try engine.makeNewRecord(kind: .password, title: "Mail")
        r.payload = .password(username: "alice@example.com", password: "hunter2-secret", website: "mail.example.com")
        r.tags = ["personal"]
        try engine.save(r)
        XCTAssertEqual(try engine.search("alice").count, 1)
        XCTAssertEqual(try engine.search("PERSONAL").count, 1)
        XCTAssertEqual(try engine.search("hunter2").count, 0, "secret values are not searchable")
        XCTAssertEqual(try engine.search(kind: .totp).count, 0)
        XCTAssertEqual(try engine.allTags(), ["personal"])
    }

    func testEditBumpsRevisionAndKeepsCreation() throws {
        try createAndUnlock()
        let r = try add("X")
        var e = r
        e.title = "Y"
        e.createdAt = 0   // attempts to change creation time are ignored
        clock += 5_000
        try engine.authorizeEdit(e.id, reason: "test")
        try engine.save(e)
        let saved = try engine.record(r.id)
        XCTAssertEqual(saved.revision, r.revision + 1)
        XCTAssertEqual(saved.createdAt, r.createdAt)
        XCTAssertEqual(saved.updatedAt, clock)
    }

    func testRecoveryDrill() throws {
        try createAndUnlock()
        _ = try add("One")
        let b = try engine.makeBackup(phrase: phrase)
        _ = try add("Two")
        let report = try engine.recoveryDrill(b.data, phrase: phrase)
        XCTAssertEqual(report.matching, 1)
        XCTAssertEqual(report.onlyInVault, 1)
        XCTAssertFalse(report.isCurrent)
        XCTAssertNotNil(engine.manifest!.lastVerifiedDrillAt)
    }

    func testKeyRotation() throws {
        try createAndUnlock()
        let r = try add("Rotate me")
        try engine.rotateKey()
        XCTAssertEqual(keys.itemCount, 1, "old key removed")
        engine.lock()
        try engine.unlock()
        XCTAssertEqual(try engine.record(r.id).title, "Rotate me")
        XCTAssertNoThrow(try engine.makeBackup(phrase: phrase), "phrase still valid after rotation")
    }

    func testDestroyVault() throws {
        try createAndUnlock()
        try engine.destroyVault()
        XCTAssertEqual(engine.state, .noVault)
        XCTAssertFalse(engine.vaultExists)
        XCTAssertEqual(keys.itemCount, 0)
    }

    func testRestoreRefusedWhileVaultUsable() throws {
        try createAndUnlock()
        let b = try engine.makeBackup(phrase: phrase)
        assertThrows(try engine.restoreFromBackup(b.data, phrase: phrase)) {
            if case .policyDenied = $0 { return true }; return false
        }
    }

    func testCreateFailureRemovesKey() throws {
        engine.faults = FailingWrite(.beforeRename)
        XCTAssertThrowsError(try engine.createVault(phrase: phrase))
        XCTAssertEqual(keys.itemCount, 0)
        XCTAssertFalse(engine.vaultExists)
    }

    func testIntegrityFailureState() throws {
        try createAndUnlock()
        _ = try add("A")
        engine.lock()
        var data = try Data(contentsOf: engine.vaultURL)
        data[data.count - 1] ^= 1
        try data.write(to: engine.vaultURL)
        XCTAssertThrowsError(try engine.unlock())
        guard case .integrityError = engine.state else { return XCTFail("\(engine.state)") }
    }
}
