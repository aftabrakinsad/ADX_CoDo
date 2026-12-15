import CryptoKit
import Foundation

public struct DrillReport: Equatable, Sendable {
    public let backupExportedAt: Int64
    public let backupItemCount: Int
    public let matching: Int
    public let differing: Int
    public let onlyInVault: Int      // items that would be lost if you restored this backup now
    public let onlyInBackup: Int
    public var isCurrent: Bool { differing == 0 && onlyInVault == 0 && onlyInBackup == 0 }
}

/// Orchestrates the vault for the app. Not thread-safe: use it from one serial queue.
/// All slow or prompting work (Touch ID, Argon2id) happens in these synchronous calls,
/// so the app runs them off the main thread.
public final class VaultEngine: @unchecked Sendable {   // confined to one serial queue by its owner
    public static let vaultFileName = "vault.svdb"

    public let directory: URL
    public let keyStore: VaultKeyStore
    public var backupProfile: KDFProfile = .standardV1
    public var backupOpenOptions = BackupOpenOptions()
    /// Argon2id profile for the fingerprint-change re-link section (tests use a fast one).
    public var rebindProfile: KDFProfile = .rebindV1
    public var now: () -> Int64 = Clock.nowMillis
    public var faults: WriteFaultInjector?
    /// Called after every successful write (the app uses it to re-apply backup exclusion).
    public var didWriteVaultFile: ((URL) -> Void)?

    public private(set) var machine: AuthStateMachine
    private var vault: LocalVault?
    private var lastAuthAt: Int64?
    /// One edit, granted by a fresh biometric check for one item; used up by the next save.
    private var editGrant: (id: RecordID, at: Int64)?
    /// How long an edit grant lasts while the editor is open.
    public static let editGrantLifetimeMs: Int64 = 15 * 60 * 1_000
    /// When this run first found the vault key unusable (shown to the user, then logged).
    public private(set) var keyLostNoticedAt: Int64?

    public var state: AuthState { machine.state }
    public var vaultURL: URL { directory.appendingPathComponent(Self.vaultFileName) }
    public var vaultExists: Bool { FileManager.default.fileExists(atPath: vaultURL.path) }

    public init(directory: URL, keyStore: VaultKeyStore) {
        self.directory = directory
        self.keyStore = keyStore
        let exists = FileManager.default.fileExists(atPath: directory.appendingPathComponent(Self.vaultFileName).path)
        self.machine = AuthStateMachine(initial: exists ? .locked : .noVault)
    }

    private func unlocked() throws -> LocalVault {
        guard machine.state == .unlocked, let v = vault else { throw VaultError.locked }
        return v
    }

    // MARK: - Lifecycle

    public func createVault(phrase: RecoveryPhrase) throws {
        guard machine.state == .noVault, !vaultExists else { throw VaultError.vaultAlreadyExists }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let vaultID = try VaultID.random()
        var raw = try SecureRandom.bytes(32)
        defer { Bytes.wipe(&raw) }
        let rebind = try RebindSection.make(phrase: phrase, vaultID: vaultID, profile: rebindProfile,
                                            biometryHash: keyStore.biometryStateHash())
        try keyStore.storeNewKey(raw, vaultID: vaultID, generation: 1)
        do {
            _ = try LocalVault.create(at: vaultURL, vaultID: vaultID, key: SymmetricKey(data: raw),
                                      keyGeneration: 1, phrase: phrase, rebind: rebind, faults: faults)
        } catch {
            try? keyStore.deleteKey(vaultID: vaultID, generation: 1)
            throw error
        }
        didWriteVaultFile?(vaultURL)
        machine.handle(.vaultCreated)
    }

    /// Asks the key store for the vault key (Touch ID) and opens the vault.
    public func unlock(reason: String = "Unlock Secret Vault") throws {
        guard machine.handle(.unlockRequested) else { throw VaultError.policyDenied("Vault cannot be unlocked now.") }
        do {
            let header = try LocalHeader.read(from: vaultURL)
            var raw = try keyStore.loadKey(vaultID: header.vaultID, generation: header.keyGeneration, reason: reason)
            defer { Bytes.wipe(&raw) }
            let opened: LocalVault
            do {
                opened = try LocalVault.open(at: vaultURL, key: SymmetricKey(data: raw))
            } catch let e as VaultError {
                if case .integrityFailure(let m) = e { machine.handle(.integrityFailure(m)) }
                else if case .unsupportedVersion(let m) = e { machine.handle(.integrityFailure("unsupported vault format: \(m)")) }
                else if case .malformedInput(let m) = e { machine.handle(.integrityFailure(m)) }
                else { machine.handle(.authFailed) }
                throw e
            }
            opened.faults = faults
            vault = opened
            lastAuthAt = now()
            machine.handle(.authSucceeded)
            try? purgeExpiredTrash()   // housekeeping must never block access
        } catch VaultError.keyNotFound {
            keyLostNoticedAt = keyLostNoticedAt ?? now()
            machine.handle(.bindingInvalidated)
            throw VaultError.keyNotFound
        } catch VaultError.authorizationFailed where biometryChangedSinceLink() == true {
            // Some systems report a re-enrolled sensor as a plain auth failure; the enrollment
            // marker tells us the key's binding is gone, so offer recovery instead of retrying.
            keyLostNoticedAt = keyLostNoticedAt ?? now()
            machine.handle(.bindingInvalidated)
            throw VaultError.keyNotFound
        } catch VaultError.authorizationCancelled {
            machine.handle(.authCancelled)
            throw VaultError.authorizationCancelled
        } catch let e {
            if machine.state == .authenticating { machine.handle(.authFailed) }
            throw e
        }
    }

    public func lock(_ event: AuthEvent = .userLocked) {
        editGrant = nil
        vault = nil
        lastAuthAt = nil
        machine.handle(event)
    }

    /// Keychain-enforced re-authentication: the key is fetched again (new Touch ID prompt)
    /// and must equal the key the vault is open with.
    public func authorize(_ op: SensitiveOperation, reason: String) throws {
        let v = try unlocked()
        guard op.requiresFreshAuthorization(lastAuthAt: lastAuthAt, now: now(),
                                            graceSeconds: v.manifest.settings.revealGraceSeconds) else { return }
        var raw = try keyStore.loadKey(vaultID: v.vaultID, generation: v.header.keyGeneration, reason: reason)
        defer { Bytes.wipe(&raw) }
        guard v.keyMatches(SymmetricKey(data: raw)) else { throw VaultError.authorizationFailed }
        lastAuthAt = now()
    }

    // MARK: - Reading

    public var manifest: Manifest? { vault?.manifest }
    public var settings: VaultSettings? { vault?.manifest.settings }

    public func record(_ id: RecordID) throws -> VaultRecord {
        guard let r = try unlocked().records[id] else { throw VaultError.recordNotFound }
        return r
    }

    /// Search over decrypted titles, tags, usernames, providers, issuers and notes. Secret
    /// values themselves are not searched. Runs in memory only; no index is ever written.
    public func search(_ query: String = "", kind: SecretKind? = nil, trashed: Bool = false,
                       tag: String? = nil) throws -> [VaultRecord] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return try unlocked().records.values.filter { r in
            guard r.isTrashed == trashed else { return false }
            if let kind, r.kind != kind { return false }
            if let tag, !r.tags.contains(tag) { return false }
            guard !q.isEmpty else { return true }
            return Self.searchableText(r).contains(q)
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func allTags() throws -> [String] {
        Array(Set(try unlocked().records.values.filter { !$0.isTrashed }.flatMap(\.tags))).sorted()
    }

    public static func searchableText(_ r: VaultRecord) -> String {
        var parts = [r.title, r.notes] + r.tags + r.customFields.filter { !$0.concealed }.map(\.label)
        switch r.payload {
        case let .password(u, _, w): parts += [u, w]
        case let .apiKey(p, _, e): parts += [p, e]
        case let .totp(_, i, a): parts += [i, a]
        default: break
        }
        return parts.joined(separator: "\n").lowercased()
    }

    // MARK: - Editing

    public func makeNewRecord(kind: SecretKind, title: String = "") throws -> VaultRecord {
        let v = try unlocked()
        let t = now()
        return VaultRecord(id: try RecordID.random(), title: title, payload: .empty(kind),
                           createdAt: t, updatedAt: t, revision: 1, originVault: v.vaultID)
    }

    /// Asks for Touch ID / Face ID to change one existing item. The grant covers the next
    /// `save` of that item (within `editGrantLifetimeMs`), so the editor asks once, up front —
    /// which also puts its show-value buttons behind the same check.
    public func authorizeEdit(_ id: RecordID, reason: String) throws {
        guard try unlocked().records[id] != nil else { throw VaultError.recordNotFound }
        try authorize(.edit, reason: reason)
        editGrant = (id, now())
    }

    /// Drops an unused edit grant (the editor was closed without saving).
    public func endEdit() { editGrant = nil }

    /// True when saving this item now would be refused for lack of a current edit grant.
    /// New items (not yet in the vault) never need one.
    public func needsEditAuthorization(_ id: RecordID) -> Bool {
        guard let v = vault, v.records[id] != nil else { return false }
        guard let g = editGrant, g.id == id else { return true }
        let age = now() - g.at
        return age < 0 || age > Self.editGrantLifetimeMs
    }

    /// Saves a new or edited record. The stored revision is bumped for edits.
    /// Changing an existing item needs `authorizeEdit` for that item first; a new item does not.
    public func save(_ record: VaultRecord) throws {
        let v = try unlocked()
        if v.records[record.id] != nil {
            let t = now()
            guard let g = editGrant, g.id == record.id,
                  t - g.at >= 0, t - g.at <= Self.editGrantLifetimeMs else {
                throw VaultError.authorizationRequired
            }
            editGrant = nil
        }
        try commitRecord(record)
    }

    private func commitRecord(_ record: VaultRecord) throws {
        let v = try unlocked()
        var r = record
        if let existing = v.records[r.id] {
            r.revision = existing.revision + 1
            r.createdAt = existing.createdAt
            r.originVault = existing.originVault
        } else {
            r.revision = 1
        }
        r.updatedAt = max(now(), r.createdAt)
        try RecordValidator.validate(r)
        try v.commit(upserts: [r])
        written()
    }

    /// Moving an item to the Trash always asks for Touch ID / Face ID first.
    public func moveToTrash(_ id: RecordID, reason: String = "move an item to the Trash") throws {
        var r = try record(id)
        guard !r.isTrashed else { return }
        try authorize(.delete, reason: reason)
        r.deletedAt = now()
        try commitRecord(r)
    }

    public func restoreFromTrash(_ id: RecordID) throws {
        var r = try record(id)
        guard r.isTrashed else { return }
        r.deletedAt = nil
        try commitRecord(r)
    }

    /// Permanently removes trashed items. Call `authorize(.destructive, …)` first.
    public func purge(_ ids: Set<RecordID>) throws {
        let v = try unlocked()
        let removable = ids.filter { v.records[$0]?.isTrashed == true }
        guard !removable.isEmpty else { return }
        try v.commit(upserts: [], removals: removable, event: "purge")
        written()
    }

    public func emptyTrash() throws {
        let v = try unlocked()
        try purge(Set(v.records.values.filter(\.isTrashed).map(\.id)))
    }

    /// Removes items that have been in Trash for more than 30 days (device clock).
    public func purgeExpiredTrash() throws {
        let v = try unlocked()
        let cutoff = now() - Int64(VaultSettings.trashRetentionDays) * 86_400_000
        let expired = Set(v.records.values.filter { ($0.deletedAt ?? .max) < cutoff }.map(\.id))
        guard !expired.isEmpty else { return }
        try v.commit(upserts: [], removals: expired, event: "trash-expired")
        written()
    }

    public func updateSettings(_ s: VaultSettings) throws {
        try s.validate()
        try unlocked().updateManifest(event: "settings-changed") { $0.settings = s }
        written()
    }

    // MARK: - Backup and recovery

    public func phraseMatchesVault(_ phrase: RecoveryPhrase) throws -> Bool {
        try unlocked().phraseMatches(phrase)
    }

    /// Builds an encrypted backup of every item (including Trash). The phrase must be this
    /// vault's recovery phrase. Call `authorize(.export, …)` first.
    public func makeBackup(phrase: RecoveryPhrase) throws -> (data: Data, revision: UInt64) {
        let v = try unlocked()
        guard v.phraseMatches(phrase) else { throw VaultError.recoveryPhraseMismatch }
        let snapshot = BackupSnapshot(sourceVault: v.vaultID, exportedAt: now(),
                                      vaultRevision: v.manifest.revision, records: Array(v.records.values))
        return (try BackupFormat.seal(snapshot, phrase: phrase, profile: backupProfile), v.manifest.revision)
    }

    /// Re-reads a written backup, decrypts it, and checks it contains exactly the vault's
    /// items at `revision`. Only then is the export recorded (clears the reminder).
    public func confirmBackupWritten(_ written: Data, phrase: RecoveryPhrase, revision: UInt64) throws {
        let v = try unlocked()
        let snap = try BackupFormat.open(written, phrase: phrase, options: backupOpenOptions)
        guard snap.sourceVault == v.vaultID, snap.vaultRevision == revision,
              snap.records.count == v.records.count,
              snap.records.allSatisfy({ r in v.records[r.id].map { RecordCodec.encodeBytes($0) == RecordCodec.encodeBytes(r) } ?? false })
        else { throw VaultError.integrityFailure("the written backup does not match the vault") }
        try v.updateManifest(event: "export") { $0.lastExport = ExportMarker(revision: revision, at: self.now()) }
        self.written()
    }

    public func planImport(_ data: Data, phrase: RecoveryPhrase) throws -> ImportPlan {
        let v = try unlocked()
        let snap = try BackupFormat.open(data, phrase: phrase, options: backupOpenOptions)
        return ImportPlanner.plan(snapshot: snap, local: v.records)
    }

    /// Applies an import as one atomic save, then re-opens the file from disk to verify it.
    public func applyImport(_ plan: ImportPlan, resolutions: [RecordID: ConflictResolution]) throws -> Int {
        let v = try unlocked()
        let changes = try ImportPlanner.changes(for: plan, resolutions: resolutions, now: now())
        guard !changes.isEmpty else { return 0 }
        try v.commit(upserts: changes, event: "import")
        written()
        try verifyOnDisk(v)
        return changes.count
    }

    /// Opens a backup and compares it to the vault without changing anything.
    public func recoveryDrill(_ data: Data, phrase: RecoveryPhrase) throws -> DrillReport {
        let v = try unlocked()
        let snap = try BackupFormat.open(data, phrase: phrase, options: backupOpenOptions)
        var matching = 0, differing = 0, onlyInBackup = 0
        for r in snap.records {
            if let l = v.records[r.id] {
                if RecordCodec.encodeBytes(l) == RecordCodec.encodeBytes(r) { matching += 1 } else { differing += 1 }
            } else {
                onlyInBackup += 1
            }
        }
        let ids = Set(snap.records.map(\.id))
        let onlyInVault = v.records.keys.filter { !ids.contains($0) }.count
        try v.updateManifest(event: "recovery-drill") { $0.lastVerifiedDrillAt = self.now() }
        written()
        return DrillReport(backupExportedAt: snap.exportedAt, backupItemCount: snap.records.count,
                           matching: matching, differing: differing, onlyInVault: onlyInVault,
                           onlyInBackup: onlyInBackup)
    }

    /// Recovery path: builds a brand-new vault (new vault ID, new key, new Keychain item)
    /// from a backup. Allowed only when there is no usable vault. The previous vault file,
    /// if any, is renamed aside rather than deleted.
    public func restoreFromBackup(_ data: Data, phrase: RecoveryPhrase) throws {
        switch machine.state {
        case .noVault, .recoveryRequired, .integrityError: break
        default: throw VaultError.policyDenied("Restore is only available when the vault can't be opened.")
        }
        let snap = try BackupFormat.open(data, phrase: phrase, options: backupOpenOptions)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let vaultID = try VaultID.random()
        var raw = try SecureRandom.bytes(32)
        defer { Bytes.wipe(&raw) }
        let staging = directory.appendingPathComponent("restore-\(vaultID).svdb")
        try? FileManager.default.removeItem(at: staging)
        let rebind = try RebindSection.make(phrase: phrase, vaultID: vaultID, profile: rebindProfile,
                                            biometryHash: keyStore.biometryStateHash())
        try keyStore.storeNewKey(raw, vaultID: vaultID, generation: 1)
        do {
            let fresh = try LocalVault.create(at: staging, vaultID: vaultID, key: SymmetricKey(data: raw),
                                              keyGeneration: 1, phrase: phrase, rebind: rebind, faults: faults)
            if !snap.records.isEmpty { try fresh.commit(upserts: snap.records, event: "restored-from-backup") }
            // Mark the restored content as backed up: it is exactly the backup's content.
            try fresh.updateManifest { $0.lastExport = ExportMarker(revision: $0.revision, at: snap.exportedAt) }
            _ = try LocalVault.open(at: staging, key: SymmetricKey(data: raw))   // verify before switching
        } catch {
            try? FileManager.default.removeItem(at: staging)
            try? keyStore.deleteKey(vaultID: vaultID, generation: 1)
            throw error
        }
        if vaultExists {
            let aside = directory.appendingPathComponent("vault-replaced-\(now()).svdb")
            try FileManager.default.moveItem(at: vaultURL, to: aside)
        }
        guard rename(staging.path, vaultURL.path) == 0 else { throw VaultError.writeFailed("could not activate restored vault") }
        written()
        machine.handle(.restoreCompleted)
    }

    /// Generates a new vault key, re-encrypts everything, and retires the old Keychain item.
    public func rotateKey() throws {
        vault = try rekey(try unlocked(), event: "key-rotated")
    }

    /// Stores a fresh key under the next generation (linked to the *current* biometric
    /// enrollment), rewrites the file under it, then deletes the previous generation's item.
    private func rekey(_ v: LocalVault, event: String,
                       rebind: (section: RebindSection, rebindKey: Data)? = nil) throws -> LocalVault {
        let oldGen = v.header.keyGeneration
        guard oldGen < UInt16.max else { throw VaultError.policyDenied("key generation limit reached") }
        let newGen = oldGen + 1
        if keyStore.presence(vaultID: v.vaultID, generation: newGen) == .present {
            try keyStore.deleteKey(vaultID: v.vaultID, generation: newGen)   // stale from an interrupted rotation
        }
        var raw = try SecureRandom.bytes(32)
        defer { Bytes.wipe(&raw) }
        try keyStore.storeNewKey(raw, vaultID: v.vaultID, generation: newGen)
        let rotated: LocalVault
        do {
            rotated = try v.rekeyed(to: SymmetricKey(data: raw), newGeneration: newGen, event: event,
                                    rebind: rebind, biometryHash: keyStore.biometryStateHash())
        } catch {
            try? keyStore.deleteKey(vaultID: v.vaultID, generation: newGen)
            throw error
        }
        written()
        try? keyStore.deleteKey(vaultID: v.vaultID, generation: oldGen)
        return rotated
    }

    // MARK: - Fingerprint-change re-link (ADR-021)

    public enum RebindStatus: Equatable, Sendable {
        /// The vault has no re-link section (made before this feature): only a backup can restore it.
        case unavailable
        /// The recovery phrase can re-link the vault. `fingerprintsChanged` is true when the
        /// biometric enrollment differs from when the vault was last linked, false when it's the
        /// same, nil when unknown.
        case available(fingerprintsChanged: Bool?)
    }

    /// Whether this vault can be re-linked with the recovery phrase. Reads only the file header.
    public func rebindStatus() -> RebindStatus {
        guard let read = try? LocalHeader.readWithRebind(from: vaultURL), read.1 != nil else { return .unavailable }
        return .available(fingerprintsChanged: biometryChangedSinceLink())
    }

    /// True/false when both the stored and the current enrollment markers are known.
    func biometryChangedSinceLink() -> Bool? {
        guard let read = try? LocalHeader.readWithRebind(from: vaultURL), let section = read.1,
              !section.biometryHash.isEmpty, let current = keyStore.biometryStateHash() else { return nil }
        return !Bytes.constantTimeEqual(section.biometryHash, current)
    }

    /// True when the open vault has a re-link section.
    public var rebindEnabled: Bool { vault?.rebind != nil }

    /// Adds the re-link section to an existing vault. Needs the vault open and its own recovery
    /// phrase; the app asks for Touch ID (`.changeSettings`) first. Also rotates the vault key.
    public func enableRebind(phrase: RecoveryPhrase) throws {
        let v = try unlocked()
        guard v.phraseMatches(phrase) else { throw VaultError.recoveryPhraseMismatch }
        let rebind = try RebindSection.make(phrase: phrase, vaultID: v.vaultID, profile: rebindProfile,
                                            biometryHash: keyStore.biometryStateHash())
        vault = try rekey(v, event: "fingerprint-recovery-on", rebind: rebind)
    }

    /// After a biometric enrollment change: proves ownership with the recovery phrase, then
    /// links the vault to the current enrollment under a brand-new key. Leaves the vault
    /// locked, so the next step is a normal Touch ID / Face ID unlock with the new fingerprint.
    public func rebindWithPhrase(_ phrase: RecoveryPhrase) throws {
        guard case .recoveryRequired = machine.state else {
            throw VaultError.policyDenied("Re-linking is only needed when the vault key is unavailable.")
        }
        let (header, sectionOpt, wrapOpt) = try LocalHeader.readWithRebind(from: vaultURL)
        guard let section = sectionOpt, let wrap = wrapOpt else { throw VaultError.rebindUnavailable }
        try throttle.checkAllowed(now: now())

        let rebindKey: Data
        do {
            rebindKey = try section.unwrapRebindKey(phrase: phrase, vaultID: header.vaultID,
                                                    allowTestProfiles: backupOpenOptions.allowTestProfiles)
        } catch VaultError.wrongRecoveryPhrase {
            throttle.recordFailure(now: now())
            throw VaultError.wrongRecoveryPhrase
        }
        var raw = try RebindSection.openKeyWrap(wrap, rebindKey: rebindKey, header: header.bytes,
                                                biometryHash: section.biometryHash)
        defer { Bytes.wipe(&raw) }
        let opened = try LocalVault.open(at: vaultURL, key: SymmetricKey(data: raw))   // full verification
        guard opened.phraseMatches(phrase) else { throw VaultError.integrityFailure("re-link phrase check failed") }
        opened.faults = faults

        let noticed = keyLostNoticedAt ?? now()
        try opened.updateManifest { $0.log("fingerprint-change-noticed", at: noticed) }
        _ = try rekey(opened, event: "fingerprint-change-confirmed")
        throttle.reset()
        keyLostNoticedAt = nil
        vault = nil
        machine.handle(.restoreCompleted)   // → locked: unlock next with the current fingerprint
    }

    /// Wrong-phrase slow-down for re-linking. Kept in a small file next to the vault; an attacker
    /// who can edit that folder can reset it, so the real protection is the Argon2id cost.
    var throttle: RebindThrottle { RebindThrottle(url: directory.appendingPathComponent("relink-attempts")) }

    /// Deletes the vault file and its key. Call `authorize(.destructive, …)` first.
    /// Does not touch backups stored elsewhere and cannot guarantee physical erasure on SSDs.
    public func destroyVault() throws {
        let v = try unlocked()
        try? keyStore.deleteKey(vaultID: v.vaultID, generation: v.header.keyGeneration)
        try FileManager.default.removeItem(at: vaultURL)
        vault = nil
        lastAuthAt = nil
        editGrant = nil
        machine.handle(.vaultDestroyed)
    }

    // MARK: - Helpers

    private func written() { didWriteVaultFile?(vaultURL) }

    private func verifyOnDisk(_ v: LocalVault) throws {
        let header = try LocalHeader.read(from: vaultURL)
        guard header == v.header else { throw VaultError.integrityFailure("vault header changed unexpectedly") }
        // Full re-open requires the key; LocalVault holds it, so re-parse via a fresh open.
        _ = try v.reopenForVerification()
    }
}

extension LocalVault {
    /// Re-reads the file from disk with the same key and checks it equals the in-memory state.
    func reopenForVerification() throws -> Bool {
        let data = try Data(contentsOf: fileURL)
        let fresh = try LocalVault.parse(data, url: fileURL, key: keyForVerification)
        guard fresh.manifest == manifest, fresh.records == records else {
            throw VaultError.integrityFailure("saved vault differs from memory")
        }
        return true
    }
}
