import AppKit
import Foundation
import SecretVaultApple
@preconcurrency import SecretVaultCore
import UniformTypeIdentifiers

enum SidebarFilter: Hashable {
    case all
    case kind(SecretKind)
    case tag(String)
    case trash
}

/// The app's single source of truth. All vault work runs on one serial queue off the
/// main thread (Touch ID prompts and Argon2id block); results are published on the main actor.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state: AuthState = .noVault
    @Published private(set) var records: [VaultRecord] = []
    @Published private(set) var manifest: Manifest?
    @Published var filter: SidebarFilter = .all
    @Published var searchText = ""
    @Published var selection: RecordID?
    @Published private(set) var revealed: Set<String> = []
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published private(set) var busy = false
    /// True while an Open/Save panel is up. Together with `busy` (Touch ID prompt in flight)
    /// this stops auto-lock from firing when a system prompt briefly takes focus.
    @Published private(set) var panelOpen = false
    var isInteractingWithSystemUI: Bool { busy || panelOpen }
    /// While a sheet is up, errors are shown inside it (see InlineError) instead of as an alert.
    @Published var sheetOpen = false

    let engine: VaultEngine
    let vaultDirectory: URL
    let keyStore: BiometricKeyStore
    private let queue = DispatchQueue(label: "com.rakinsadaftab.secretvault.engine", qos: .userInitiated)
    private var lastActivity = Date()
    private var idleTimer: Timer?
    private var revealTimers: [String: Timer] = [:]
    private var toastTask: Task<Void, Never>?

    init() {
        let dir: URL
        var setupError: String?
        do {
            dir = try FileProtection.vaultDirectory()
        } catch {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("SecretVault-unavailable")
            setupError = "Could not prepare the vault folder: \(error.localizedDescription)"
        }
        vaultDirectory = dir
        keyStore = BiometricKeyStore()
        engine = VaultEngine(directory: dir, keyStore: keyStore)
        engine.didWriteVaultFile = { url in try? FileProtection.excludeFromBackup(url) }
        state = engine.state
        errorMessage = setupError
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIdle() }
        }
    }

    // MARK: Engine access

    private func perform<T>(_ work: @escaping (VaultEngine) throws -> T) async throws -> T {
        let engine = self.engine
        return try await withCheckedThrowingContinuation { cont in
            queue.async { cont.resume(with: Result { try work(engine) }) }
        }
    }

    /// Runs an operation, publishes fresh state, and reports errors in the UI.
    @discardableResult
    private func run<T>(_ work: @escaping (VaultEngine) throws -> T) async -> T? {
        busy = true
        defer { busy = false }
        do {
            let value = try await perform(work)
            await refresh()
            return value
        } catch VaultError.authorizationCancelled {
            await refresh()
            return nil
        } catch {
            await refresh()
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func refresh() async {
        let snapshot = try? await perform { e -> (AuthState, [VaultRecord], Manifest?) in
            let recs = e.state == .unlocked ? ((try? e.search()) ?? []) + ((try? e.search(trashed: true)) ?? []) : []
            return (e.state, recs, e.manifest)
        }
        guard let snap = snapshot else { return }
        let (s, recs, m) = snap
        state = s
        records = recs
        manifest = m
        if s != .unlocked {
            revealed.removeAll()
            revealTimers.values.forEach { $0.invalidate() }
            revealTimers.removeAll()
            selection = nil
        }
        if let sel = selection, !recs.contains(where: { $0.id == sel }) { selection = nil }
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: Lifecycle

    func createVault(phrase: RecoveryPhrase) async -> Bool {
        guard await run({ try $0.createVault(phrase: phrase) }) != nil else { return false }
        await unlock()
        return true
    }

    func unlock() async {
        await run { try $0.unlock(reason: "unlock Secret Vault") }
        lastActivity = Date()
    }

    func lock(_ event: AuthEvent = .userLocked) {
        SecureClipboard.shared.clearIfStillOwned()
        revealed.removeAll()
        Task { await run { $0.lock(event) } }
    }

    func noteActivity() { lastActivity = Date() }

    private func checkIdle() {
        guard state == .unlocked, let timeout = manifest?.settings.idleTimeoutSeconds else { return }
        if Date().timeIntervalSince(lastActivity) > TimeInterval(timeout) { lock(.idleTimeout) }
    }

    // MARK: Lists

    var visibleRecords: [VaultRecord] {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        return records.filter { r in
            switch filter {
            case .all: if r.isTrashed { return false }
            case .kind(let k): if r.isTrashed || r.kind != k { return false }
            case .tag(let t): if r.isTrashed || !r.tags.contains(t) { return false }
            case .trash: if !r.isTrashed { return false }
            }
            return q.isEmpty || VaultEngine.searchableText(r).contains(q)
        }
    }

    var allTags: [String] { Array(Set(records.filter { !$0.isTrashed }.flatMap(\.tags))).sorted() }
    var trashCount: Int { records.filter(\.isTrashed).count }
    func count(_ kind: SecretKind) -> Int { records.filter { !$0.isTrashed && $0.kind == kind }.count }

    // MARK: Reveal / copy (Keychain-enforced re-authentication)

    func isRevealed(_ key: String) -> Bool { revealed.contains(key) }

    func reveal(_ key: String) async {
        guard await run({ try $0.authorize(.reveal, reason: "reveal a secret") }) != nil else { return }
        revealed.insert(key)
        revealTimers[key]?.invalidate()
        revealTimers[key] = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.revealed.remove(key) }
        }
    }

    func hide(_ key: String) { revealed.remove(key) }

    func copy(_ value: String, label: String) async {
        guard let settings = manifest?.settings else { return }
        guard settings.macClipboardEnabled else {
            errorMessage = "Copying is turned off. Turn it on in Settings → Clipboard if you accept that macOS Universal Clipboard may share copied secrets with your other nearby Apple devices."
            return
        }
        guard await run({ try $0.authorize(.copy, reason: "copy \(label)") }) != nil else { return }
        SecureClipboard.shared.copy(value, clearAfter: settings.clipboardClearSeconds)
        showToast("\(label) copied — clears in \(settings.clipboardClearSeconds)s if unchanged.")
    }

    // MARK: Editing

    func newRecord(kind: SecretKind) async -> VaultRecord? {
        await run { try $0.makeNewRecord(kind: kind) }
    }

    func save(_ record: VaultRecord) async -> Bool {
        guard await run({ try $0.save(record) }) != nil else { return false }
        selection = record.id
        return true
    }

    func moveToTrash(_ id: RecordID) async {
        await run { try $0.moveToTrash(id) }
        showToast("Moved to Trash. Items are deleted permanently after 30 days.")
    }

    func restoreFromTrash(_ id: RecordID) async { await run { try $0.restoreFromTrash(id) } }

    func purge(_ id: RecordID) async {
        await run { (e: VaultEngine) -> Void in
            try e.authorize(.destructive, reason: "permanently delete an item")
            try e.purge([id])
        }
    }

    func emptyTrash() async {
        await run { (e: VaultEngine) -> Void in
            try e.authorize(.destructive, reason: "empty the Trash")
            try e.emptyTrash()
        }
    }

    func toggleRecoveryCode(_ recordID: RecordID, codeID: RecordID) async {
        guard var r = records.first(where: { $0.id == recordID }),
              case .recoveryCodes(var codes) = r.payload,
              let i = codes.firstIndex(where: { $0.id == codeID }) else { return }
        codes[i].used.toggle()
        r.payload = .recoveryCodes(codes: codes)
        await run { try $0.save(r) }
    }

    // MARK: Settings and maintenance

    func updateSettings(_ s: VaultSettings) async -> Bool {
        await run { (e: VaultEngine) -> Void in
            try e.authorize(.changeSettings, reason: "change Secret Vault settings")
            try e.updateSettings(s)
        } != nil
    }

    func rotateKey() async {
        if await run({ (e: VaultEngine) -> Void in
            try e.authorize(.destructive, reason: "rotate the vault key")
            try e.rotateKey()
        }) != nil { showToast("Vault key rotated. Existing backups still open with your recovery phrase.") }
    }

    func destroyVault() async {
        await run { (e: VaultEngine) -> Void in
            try e.authorize(.destructive, reason: "delete this vault")
            try e.destroyVault()
        }
    }

    // MARK: Backup files

    static let backupType = UTType(exportedAs: "com.rakinsadaftab.secretvault.backup", conformingTo: .data)

    func chooseBackupFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.backupType, .data]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Secret Vault backup (.svbackup)"
        panelOpen = true
        defer { panelOpen = false }
        return panel.runModal() == .OK ? panel.url : nil
    }

    func readBackupFile(_ url: URL) -> Data? {
        do {
            let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            guard size <= BackupFormat.maxFileBytes else {
                errorMessage = VaultError.resourceLimitExceeded("backup larger than 64 MiB").localizedDescription
                return nil
            }
            let data = try Data(contentsOf: url)
            _ = try BackupFormat.preflight(data)
            return data
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Export: check phrase → choose location → Touch ID → encrypt → write → read back → verify → record.
    func exportBackup(phrase: RecoveryPhrase) async -> Bool {
        guard await run({ try $0.phraseMatchesVault(phrase) }) == true else {
            if errorMessage == nil { errorMessage = VaultError.recoveryPhraseMismatch.localizedDescription }
            return false
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.backupType]
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
        panel.nameFieldStringValue = "Secret Vault Backup \(stamp).svbackup"
        panel.message = "Store backups somewhere you control. They are encrypted with your recovery phrase."
        panelOpen = true
        let response = panel.runModal()
        panelOpen = false
        guard response == .OK, let url = panel.url else { return false }

        guard let made = await run({ e -> (Data, UInt64) in
            try e.authorize(.export, reason: "export an encrypted backup")
            let b = try e.makeBackup(phrase: phrase)
            return (b.data, b.revision)
        }) else { return false }
        do {
            do { try made.0.write(to: url, options: [.atomic]) } catch { try made.0.write(to: url) }
            let written = try Data(contentsOf: url)
            guard await run({ try $0.confirmBackupWritten(written, phrase: phrase, revision: made.1) }) != nil else { return false }
            showToast("Backup exported and verified.")
            return true
        } catch {
            errorMessage = "Writing the backup failed: \(error.localizedDescription)"
            return false
        }
    }

    func planImport(data: Data, phrase: RecoveryPhrase) async -> ImportPlan? {
        await run { try $0.planImport(data, phrase: phrase) }
    }

    func applyImport(_ plan: ImportPlan, resolutions: [RecordID: ConflictResolution]) async -> Bool {
        guard let n = await run({ try $0.applyImport(plan, resolutions: resolutions) }) else { return false }
        showToast(n == 0 ? "Nothing to import — everything already matches." : "Imported \(n) item\(n == 1 ? "" : "s").")
        return true
    }

    func recoveryDrill(data: Data, phrase: RecoveryPhrase) async -> DrillReport? {
        await run { try $0.recoveryDrill(data, phrase: phrase) }
    }

    func restore(data: Data, phrase: RecoveryPhrase) async -> Bool {
        guard await run({ try $0.restoreFromBackup(data, phrase: phrase) }) != nil else { return false }
        await unlock()
        return true
    }

    // MARK: Diagnostics

    struct Diagnostics {
        var appVersion: String
        var vaultPath: String
        var vaultExists: Bool
        var permissions: String
        var excludedFromBackup: String
        var signing: SigningInfo
        var biometry: BiometryStatus
        var keyPresence: String
    }

    func diagnostics() async -> Diagnostics {
        let url = engine.vaultURL
        let presence = (try? await perform { e -> String in
            guard e.vaultExists, let h = try? LocalHeader.read(from: e.vaultURL) else { return "no vault" }
            return "\(e.keyStore.presence(vaultID: h.vaultID, generation: h.keyGeneration)) (generation \(h.keyGeneration))"
        }) ?? "unknown"
        let info = Bundle.main.infoDictionary
        return Diagnostics(
            appVersion: "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))",
            vaultPath: url.path,
            vaultExists: FileManager.default.fileExists(atPath: url.path),
            permissions: FileProtection.posixPermissions(url).map { String($0, radix: 8) } ?? "-",
            excludedFromBackup: FileProtection.isExcludedFromBackup(url).map { $0 ? "yes" : "NO" } ?? "-",
            signing: SigningInfo.current(),
            biometry: BiometryStatus.current(),
            keyPresence: presence)
    }

    func vaultKeyPresence() async -> KeyPresence {
        (try? await perform { e -> KeyPresence in
            guard let h = try? LocalHeader.read(from: e.vaultURL) else { return .missing }
            return e.keyStore.presence(vaultID: h.vaultID, generation: h.keyGeneration)
        }) ?? .unknown(0)
    }

    /// Runs blocking proof-of-concept work off the main thread.
    func runPoC(_ work: @escaping () -> Void) async {
        busy = true
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { work(); c.resume() }
        }
        busy = false
    }
}
