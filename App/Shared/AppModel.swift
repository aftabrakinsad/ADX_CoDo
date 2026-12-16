import Foundation
import LocalAuthentication
import SecretVaultApple
@preconcurrency import SecretVaultCore
import SwiftUI
import os
#if os(macOS)
import AppKit
#endif

enum SidebarFilter: Hashable {
    case all
    case kind(SecretKind)
    case tag(String)
    case trash
}

enum ActiveSheet: Identifiable {
    case edit(VaultRecord, isNew: Bool)
    case export, importBackup, settings, drill, diagnostics, enableRelink, developerTools, about

    var id: String {
        switch self {
        case .edit(let r, _): return "edit-\(r.id)"
        case .export: return "export"
        case .importBackup: return "import"
        case .settings: return "settings"
        case .drill: return "drill"
        case .diagnostics: return "diagnostics"
        case .enableRelink: return "enable-relink"
        case .developerTools: return "developer-tools"
        case .about: return "about"
        }
    }
}

/// An encrypted backup ready to be written, plus what is needed to verify it afterwards.
struct PreparedExport {
    let document: BackupDocument
    let revision: UInt64
    let phrase: RecoveryPhrase
}

/// The app's single source of truth. All vault work runs on one serial queue off the
/// main thread (biometric prompts and Argon2id block); results are published on the main actor.
struct AuthPrompt: Identifiable, @unchecked Sendable {
    let id = UUID()
    let context: LAContext
    let reason: String
    /// Cancels the pending check; the keychain request then fails as "cancelled".
    func cancel() { context.invalidate() }
}

private let authLog = Logger(subsystem: "com.rakinsadaftab.secretvault", category: "auth")

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state: AuthState = .noVault
    @Published private(set) var records: [VaultRecord] = []
    @Published private(set) var manifest: Manifest?
    /// Fingerprint-change re-link (ADR-021).
    @Published private(set) var rebindEnabled = false
    @Published private(set) var rebindStatus: VaultEngine.RebindStatus = .unavailable
    @Published private(set) var keyLostNoticedAt: Int64?
    @Published var filter: SidebarFilter = .all
    @Published var searchText = ""
    @Published var selection: RecordID?
    @Published var sheet: ActiveSheet?
    @Published private(set) var revealed: Set<String> = []
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published private(set) var busy = false
    /// A biometric check waiting for the user's finger, shown in-window (macOS).
    @Published var authPrompt: AuthPrompt?
    /// True while a file importer/exporter is up. Together with `busy` (biometric prompt in flight)
    /// this stops auto-lock from firing when a system prompt briefly takes focus.
    @Published var panelOpen = false
    /// While a sheet is up, errors are shown inside it (InlineError) instead of as an alert.
    @Published var sheetOpen = false
    var isInteractingWithSystemUI: Bool { busy || panelOpen }
    var isUnlocked: Bool { if case .unlocked = state { return true } else { return false } }

    let engine: VaultEngine
    let vaultDirectory: URL
    let keyStore: VaultKeyStore
    let biometry: BiometryStatus
    #if DEBUG
    private(set) var demo: DemoConfig?
    #endif
    private let queue = DispatchQueue(label: "com.rakinsadaftab.secretvault.engine", qos: .userInitiated)
    private var lastActivity = Date()
    private var idleTimer: Timer?
    private var revealTimers: [String: Timer] = [:]
    private var toastTask: Task<Void, Never>?

    var biometryName: String { biometry.kind == "None" ? "biometrics" : biometry.kind }

    /// Which column a compact (iPhone) layout starts on.
    var initialCompactColumn: NavigationSplitViewColumn {
        // On iPhone the item list is the split view's first column; on the Mac it is the middle one.
        let list: NavigationSplitViewColumn = Platform.isMac ? .content : .sidebar
        #if DEBUG
        if let demo {
            switch demo.compactColumn {
            case .sidebar, .content: return list
            case .detail: return .detail
            }
        }
        #endif
        return selection == nil ? list : .detail
    }

    convenience init() {
        #if DEBUG
        if let demo = DemoConfig.fromLaunchArguments() {
            self.init(demo: demo)
            return
        }
        #endif
        var setupError: String?
        let dir: URL
        do {
            dir = try FileProtection.vaultDirectory()
        } catch {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("SecretVault-unavailable")
            setupError = "Could not prepare the vault folder: \(error.localizedDescription)"
        }
        self.init(directory: dir, keyStore: BiometricKeyStore())
        errorMessage = setupError
    }

    init(directory: URL, keyStore: VaultKeyStore) {
        vaultDirectory = directory
        self.keyStore = keyStore
        biometry = BiometryStatus.current()
        engine = VaultEngine(directory: directory, keyStore: keyStore)
        engine.didWriteVaultFile = { url in try? FileProtection.excludeFromBackup(url) }
        state = engine.state
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIdle() }
        }
        #if os(macOS)
        // Show Touch ID inside our window; a separate system dialog can open on another Space.
        if let store = keyStore as? BiometricKeyStore {
            store.presenter = .init(
                willBegin: { [weak self] context, reason in
                    MainActor.assumeIsolated { self?.authPrompt = AuthPrompt(context: context, reason: reason) }
                },
                didEnd: { [weak self] in
                    MainActor.assumeIsolated { self?.authPrompt = nil }
                })
        }
        #endif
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
        let snapshot = try? await perform { e -> (AuthState, [VaultRecord], Manifest?, Bool, VaultEngine.RebindStatus, Int64?) in
            let recs = e.state == .unlocked ? ((try? e.search()) ?? []) + ((try? e.search(trashed: true)) ?? []) : []
            var relink = VaultEngine.RebindStatus.unavailable
            if case .recoveryRequired = e.state { relink = e.rebindStatus() }
            return (e.state, recs, e.manifest, e.rebindEnabled, relink, e.keyLostNoticedAt)
        }
        guard let snap = snapshot else { return }
        let (s, recs, m, relinkOn, relink, noticed) = snap
        state = s
        records = recs
        manifest = m
        rebindEnabled = relinkOn
        rebindStatus = relink
        keyLostNoticedAt = noticed
        if s != .unlocked {
            revealed.removeAll()
            revealTimers.values.forEach { $0.invalidate() }
            revealTimers.removeAll()
            selection = nil
            sheet = nil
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
        busy = true
        defer { busy = false }
        authLog.notice("unlock: requested (state \(String(describing: self.state), privacy: .public))")
        #if os(macOS)
        // The Touch ID sheet is shown for the frontmost app; make sure that's us.
        NSApplication.shared.activate()
        #endif
        let outcome: String
        do {
            try await perform { try $0.unlock(reason: "unlock Secret Vault") }
            outcome = "unlocked"
        } catch VaultError.authorizationCancelled {
            outcome = "cancelled"
            autoUnlockPaused = true
            showToast("\(biometryName) was cancelled. Choose Unlock to try again.")
        } catch {
            outcome = "failed: \(error.localizedDescription)"
            autoUnlockPaused = true
            errorMessage = error.localizedDescription
        }
        authLog.notice("unlock: \(outcome, privacy: .public)")
        await refresh()
        lastActivity = Date()
    }

    func lock(_ event: AuthEvent = .userLocked) {
        SecureClipboard.shared.clearIfStillOwned()
        revealed.removeAll()
        sheet = nil
        Task { await run { $0.lock(event) } }
    }

    func noteActivity() { lastActivity = Date() }

    // MARK: Automatic biometric prompt

    /// The lock screen asks for Touch ID / Face ID by itself when it comes up and when the user
    /// comes back to the app, so there's nothing to click. After a cancel or a failure it waits
    /// (the Unlock button still works) until the user leaves and returns, or the vault locks again.
    private var autoUnlockPaused = false
    private var leftWhileLocked = false

    func lockScreenAppeared() async {
        autoUnlockPaused = false
        await autoUnlock()
    }

    func appDidBecomeActive() async {
        guard leftWhileLocked else { return }
        leftWhileLocked = false
        autoUnlockPaused = false
        await autoUnlock()
    }

    func appWillResignActive() {
        // A biometric prompt in flight can briefly take focus; that isn't "leaving".
        if state == .locked, !busy, authPrompt == nil { leftWhileLocked = true }
    }

    private func autoUnlock() async {
        guard state == .locked, !busy, authPrompt == nil, !autoUnlockPaused, biometry.available else { return }
        #if DEBUG
        if demo != nil { return }
        #endif
        #if os(macOS)
        // Only prompt while the user is looking at us; otherwise do it when they switch back.
        guard NSApplication.shared.isActive else { leftWhileLocked = true; return }
        #endif
        await unlock()
    }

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

    var filterTitle: String {
        switch filter {
        case .all: return "All Items"
        case .kind(let k): return k.displayName
        case .tag(let t): return "#\(t)"
        case .trash: return "Trash"
        }
    }

    var allTags: [String] { Array(Set(records.filter { !$0.isTrashed }.flatMap(\.tags))).sorted() }
    var trashCount: Int { records.filter(\.isTrashed).count }
    var activeCount: Int { records.filter { !$0.isTrashed }.count }
    func count(_ kind: SecretKind) -> Int { records.filter { !$0.isTrashed && $0.kind == kind }.count }

    // MARK: Reveal / copy (Keychain-enforced re-authentication)

    func isRevealed(_ key: String) -> Bool { revealed.contains(key) }

    func reveal(_ key: String) async {
        guard await run({ try $0.authorize(.reveal, reason: "reveal a secret") }) != nil else { return }
        markRevealed(key)
    }

    private func markRevealed(_ key: String) {
        revealed.insert(key)
        revealTimers[key]?.invalidate()
        revealTimers[key] = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.revealed.remove(key) }
        }
    }

    func hide(_ key: String) { revealed.remove(key) }

    func copy(_ value: String, label: String) async {
        guard let settings = manifest?.settings else { return }
        #if os(macOS)
        guard settings.macClipboardEnabled else {
            errorMessage = "Copying is turned off. Turn it on in Settings → Clipboard if you accept that Universal Clipboard may share copied secrets with your other nearby Apple devices."
            return
        }
        #endif
        guard await run({ try $0.authorize(.copy, reason: "copy a value") }) != nil else { return }
        SecureClipboard.shared.copy(value, clearAfter: settings.clipboardClearSeconds)
        showToast("\(label) copied — clears in \(settings.clipboardClearSeconds)s.")
    }

    // MARK: Editing

    func newRecord(kind: SecretKind) async -> VaultRecord? {
        await run { try $0.makeNewRecord(kind: kind) }
    }

    func startNewItem(_ kind: SecretKind) {
        Task { if let r = await newRecord(kind: kind) { sheet = .edit(r, isNew: true) } }
    }

    func save(_ record: VaultRecord) async -> Bool {
        let saved = await run { (e: VaultEngine) -> Void in
            // If the editor stayed open past the edit permission, ask again rather than lose the changes.
            if e.needsEditAuthorization(record.id) {
                try e.authorizeEdit(record.id, reason: "save your changes")
            }
            try e.save(record)
        }
        guard saved != nil else { return false }
        selection = record.id
        return true
    }

    /// Opens the editor for an existing item after a fresh Touch ID / Face ID check.
    func beginEdit(_ record: VaultRecord) async {
        let granted = await run({ try $0.authorizeEdit(record.id, reason: "edit an item") })
        if granted != nil { sheet = .edit(record, isNew: false) }
    }

    /// The editor closed without saving: drop the unused edit permission.
    func endEdit() async { await run { $0.endEdit() } }

    func moveToTrash(_ id: RecordID) async {
        guard await run({ try $0.moveToTrash(id, reason: "move an item to the Trash") }) != nil else { return }
        showToast("Moved to Trash. Items are deleted permanently after 30 days.")
    }

    // Touch ID / Face ID reason strings never include item titles or other vault content:
    // macOS writes the reason text to its system log, which is outside the encrypted vault.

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
        let verb = codes[i].used ? "mark a recovery code as used" : "mark a recovery code as unused"
        await run { (e: VaultEngine) -> Void in
            try e.authorizeEdit(r.id, reason: verb)
            try e.save(r)
        }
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

    /// Reads a user-picked backup with size and structure checks before anything else.
    func loadBackup(from url: URL) -> Data? {
        do {
            return try withSecurityScope(url) {
                let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
                guard size <= BackupFormat.maxFileBytes else {
                    throw VaultError.resourceLimitExceeded("backup larger than 64 MiB")
                }
                let data = try Data(contentsOf: url)
                _ = try BackupFormat.preflight(data, options: engine.backupOpenOptions)
                return data
            }
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Export step 1: phrase check → biometric check → encrypt. The view then shows the system exporter.
    func prepareExport(phrase: RecoveryPhrase) async -> PreparedExport? {
        guard await run({ try $0.phraseMatchesVault(phrase) }) == true else {
            if errorMessage == nil { errorMessage = VaultError.recoveryPhraseMismatch.localizedDescription }
            return nil
        }
        guard let made = await run({ (e: VaultEngine) -> (Data, UInt64) in
            try e.authorize(.export, reason: "export an encrypted backup")
            let b = try e.makeBackup(phrase: phrase)
            return (b.data, b.revision)
        }) else { return nil }
        return PreparedExport(document: BackupDocument(data: made.0), revision: made.1, phrase: phrase)
    }

    /// Export step 2: read the written file back, decrypt it and compare before clearing the reminder.
    func confirmExport(_ prepared: PreparedExport, writtenTo url: URL) async -> Bool {
        let written: Data
        do {
            written = try withSecurityScope(url) { try Data(contentsOf: url) }
        } catch {
            errorMessage = "The backup was saved but couldn't be read back to verify it: \(error.localizedDescription)"
            return false
        }
        guard await run({ try $0.confirmBackupWritten(written, phrase: prepared.phrase, revision: prepared.revision) }) != nil
        else { return false }
        showToast("Backup exported and verified.")
        return true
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

    /// Security Diagnostics shows where the vault lives, its key generation and history, so
    /// opening it always asks for Touch ID / Face ID first.
    func openDiagnostics() async {
        guard await run({ try $0.authorize(.viewDiagnostics, reason: "view security diagnostics") }) != nil else { return }
        sheet = .diagnostics
    }

    /// Developer Tools (self-tests) sit behind their own fresh Touch ID check.
    func openDeveloperTools() async {
        guard await run({ try $0.authorize(.developerTools, reason: "open developer tools") }) != nil else { return }
        sheet = .developerTools
    }

    // MARK: Fingerprint-change re-link (ADR-021)

    /// Proves ownership with the recovery phrase after a fingerprint / Face ID change and links
    /// the vault to the current enrollment. The lock screen then asks for Touch ID / Face ID.
    func relink(phrase: RecoveryPhrase) async -> Bool {
        guard await run({ try $0.rebindWithPhrase(phrase) }) != nil else { return false }
        showToast("Confirmed. Secret Vault now uses your current \(biometryName).")
        return true
    }

    /// Turns the re-link on for a vault made before it existed (needs Touch ID and the phrase).
    func enableRelink(phrase: RecoveryPhrase) async -> Bool {
        let ok = await run({ (e: VaultEngine) -> Void in
            try e.authorize(.changeSettings, reason: "turn on fingerprint-change protection")
            try e.enableRebind(phrase: phrase)
        }) != nil
        if ok { showToast("Turned on. If \(biometryName) changes, your recovery phrase confirms it's you.") }
        return ok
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

    // MARK: Debug demo (compiled out of Release)

    #if DEBUG
    /// Builds a throw-away vault in a temporary folder with an in-memory key store and synthetic
    /// data, then opens the requested screen. Used only to render screenshots for layout review.
    convenience init(demo: DemoConfig) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SecretVault-demo-\(UUID().uuidString)")
        let keys = InMemoryKeyStore()
        self.init(directory: dir, keyStore: keys)
        self.demo = demo
        engine.backupProfile = .testOnlyFast
        engine.backupOpenOptions = BackupOpenOptions(allowTestProfiles: true)
        let e = engine
        let setup: () throws -> (RecordID?, ImportPlan?) = { try DemoData.populate(engine: e, keys: keys, config: demo) }
        let result = queue.sync { try? setup() }
        demoPlan = result?.1
        if let id = result?.0 { selection = id }
        filter = demo.filter
        if demo.revealAll, let id = selection { ["password", "key", "codes", "totp", "ssh", "note", "totp-seed"].forEach { markRevealed("\(id)/\($0)") } }
        Task { @MainActor in
            await self.refresh()
            if let id = self.selection { self.selection = id }
            self.sheet = demo.sheet(model: self)
            #if os(macOS)
            if demo.screen.hasPrefix("touchid") { await self.showDemoTouchIDPrompt() }
            #endif
        }
    }

    #if os(macOS)
    /// Puts the real in-window Touch ID card on screen (sensor armed, nothing is unlocked by it)
    /// so its layout can be captured. Evaluates a plain policy, not the vault key.
    private func showDemoTouchIDPrompt() async {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        authPrompt = AuthPrompt(context: context, reason: "unlock Secret Vault")
        try? await Task.sleep(nanoseconds: 300_000_000)
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "unlock Secret Vault") { _, _ in }
    }
    #endif

    private(set) var demoPlan: ImportPlan?
    #endif
}
