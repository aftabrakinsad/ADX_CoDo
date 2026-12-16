import SecretVaultApple
import SecretVaultCore
import SwiftUI

struct SettingsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var s = VaultSettings()
    @State private var confirmDelete = false
    @State private var deleteText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AdaptiveStepper("Lock after \(s.idleTimeoutSeconds) seconds idle", value: $s.idleTimeoutSeconds,
                            in: VaultSettings.idleTimeoutRange, step: 15)
                    Text("The vault also locks immediately when you leave the app, and when the device sleeps or locks.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    AdaptiveStepper(s.revealGraceSeconds == 0 ? "\(model.biometryName) for every reveal or copy"
                                                      : "Reuse \(model.biometryName) for \(s.revealGraceSeconds)s",
                            value: $s.revealGraceSeconds, in: VaultSettings.revealGraceRange, step: 15)
                    Text("Editing, deleting, export, settings, security diagnostics and key rotation always ask for \(model.biometryName).")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: { Text("Locking") }

                Section {
                    #if os(macOS)
                    Toggle("Allow copying secrets on this Mac", isOn: $s.macClipboardEnabled)
                    if s.macClipboardEnabled {
                        Label {
                            Text("Universal Clipboard can send anything you copy to your other nearby Apple devices signed in to the same Apple Account. Secret Vault can't prevent that for a single copy. Turn Handoff off in System Settings → General → AirDrop & Handoff if that matters to you.")
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(.caption)
                    }
                    #else
                    Text("Copies are kept on this device only and expire automatically.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    #endif
                    AdaptiveStepper("Clear after \(s.clipboardClearSeconds) seconds", value: $s.clipboardClearSeconds,
                            in: VaultSettings.clipboardClearRange, step: 5)
                } header: { Text("Clipboard") }

                Section {
                    LabeledContent("If \(model.biometryName) changes") {
                        Text(model.rebindEnabled ? "Your recovery phrase confirms it's you" : "Only a backup file can restore the vault")
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !model.rebindEnabled {
                        Button("Turn On Fingerprint-Change Protection…") { model.sheet = .enableRelink }
                    }
                    Button("Rotate vault key…") { Task { await model.rotateKey() } }
                    Text("Re-encrypts everything under a new random key and replaces the Keychain item. Your recovery phrase and existing backups keep working.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let d = model.manifest?.lastVerifiedDrillAt {
                        LabeledContent("Last recovery drill", value: Format.date(d))
                    } else {
                        Text("No recovery drill yet. Run one from the sidebar.").font(.caption).foregroundStyle(.orange)
                    }
                } header: { Text("Keys and recovery") }

                Section {
                    Button("Security diagnostics…") { Task { await model.openDiagnostics() } }
                }

                Section {
                    Button("Delete this vault…", role: .destructive) { confirmDelete = true }
                    if confirmDelete {
                        Text("This deletes the vault file and its key on this \(Platform.deviceNoun). Backup files you exported are not affected. Type DELETE to confirm.")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("DELETE", text: $deleteText).secretTextInput()
                        Button("Delete Vault", role: .destructive) {
                            Task {
                                await model.destroyVault()
                                if model.state == .noVault { dismiss() }
                            }
                        }
                        .disabled(deleteText != "DELETE")
                    }
                } header: { Text("Danger zone") }

                if model.errorMessage != nil { Section { InlineError() } }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { if await model.updateSettings(s) { dismiss() } } }
                        .disabled(s == model.manifest?.settings || model.busy)
                }
            }
        }
        .sheetSize(width: 600, height: 660)
        .onAppear { if let current = model.manifest?.settings { s = current } }
    }
}

struct DiagnosticsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var diag: AppModel.Diagnostics?
    #if os(macOS)
    @State private var poc: SecurityProofOfConcept?
    @State private var results: [SecurityProofOfConcept.Result] = []
    @State private var consentP07 = false
    @State private var p06Shown = false
    @State private var p06Released = false
    #endif

    var body: some View {
        NavigationStack {
            Form {
                if let d = diag {
                    Section("This installation (no secrets shown)") {
                        LabeledContent("App version", value: d.appVersion)
                        #if os(macOS)
                        LabeledContent("Signing team", value: d.signing.teamIdentifier ?? "not team-signed")
                        #endif
                        LabeledContent("Biometrics", value: d.biometry.available ? d.biometry.kind : "unavailable — \(d.biometry.problem ?? "")")
                        LabeledContent("Vault file") {
                            Text(d.vaultExists ? d.vaultPath : "none")
                                .font(.caption.monospaced()).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                        }
                        LabeledContent("File permissions", value: d.permissions)
                        LabeledContent("Excluded from backup", value: d.excludedFromBackup)
                        LabeledContent("Vault key in Keychain", value: d.keyPresence)
                        if let m = model.manifest {
                            LabeledContent("Content revision", value: "\(m.revision)")
                            LabeledContent("Items", value: "\(m.entries.count)")
                            LabeledContent("Unbacked changes", value: m.hasUnbackedChanges ? "yes" : "no")
                        }
                    }
                }
                if let m = model.manifest, !m.events.isEmpty {
                    Section("Recent activity (encrypted log)") {
                        ForEach(Array(m.events.suffix(20).reversed().enumerated()), id: \.offset) { _, e in
                            LabeledContent(AuditEvent.label(for: e.type), value: Format.date(e.at))
                        }
                    }
                }
                #if os(macOS)
                pocSection
                #endif
            }
            .formStyle(.grouped)
            .navigationTitle("Security Diagnostics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheetSize(width: 720, height: 720)
        .task {
            diag = await model.diagnostics()
            #if os(macOS)
            poc = SecurityProofOfConcept(evidenceURL: model.vaultDirectory.appendingPathComponent("poc-evidence.json"))
            reload()
            #endif
        }
    }

    #if os(macOS)
    @ViewBuilder private var pocSection: some View {
        Section {
            Text("These tests use a separate synthetic key, never your vault key. Run them in order. Results are saved to poc-evidence.json in the vault folder (no key material).")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            pocRow("MAC-P01", "Run preflight") { $0.p01Preflight() }
            pocRow("MAC-P02", "Create test key") { $0.p02Create() }
            pocRow("MAC-P03", "Read with Touch ID") { $0.p03AuthorisedRead() }
            pocRow("MAC-P04", "Read, then press Cancel") { $0.p04Cancellation() }
            pocRow("MAC-P05", "Read with a wrong finger") { $0.p05Failure() }
            VStack(alignment: .leading, spacing: 8) {
                resultRow("MAC-P06")
                Toggle("The prompt offered a password option", isOn: $p06Shown)
                Toggle("Entering the Mac password released the key", isOn: $p06Released)
                Button("Record MAC-P06") { poc?.p06PasswordFallback(observedPasswordOption: p06Shown, passwordReleasedKey: p06Released); reload() }
            }
            VStack(alignment: .leading, spacing: 8) {
                resultRow("MAC-P07")
                Text("Destructive: changing fingerprints also invalidates Touch ID-bound items of OTHER apps and THIS vault's key. Export a verified backup first.")
                    .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Toggle("I exported a verified backup and consent to changing my Touch ID enrollment", isOn: $consentP07)
                Button("I changed enrollment — check now") { runPoC { $0.p07AfterEnrollmentChange() } }
                    .disabled(!consentP07)
            }
            VStack(alignment: .leading, spacing: 8) {
                resultRow("MAC-P08")
                AdaptiveStack(spacing: 8) {
                    Button("Read twice") { runPoC { try? $0.p08ReadTwice() } }
                    Button("Both prompted") { poc?.p08NoReuse(promptedTwice: true); reload() }
                    Button("Second did not prompt") { poc?.p08NoReuse(promptedTwice: false); reload() }
                }
            }
            pocRow("MAC-P09", "Read after restart/logout") { $0.p09AfterRestart() }
            pocRow("MAC-P10", "Inspect Keychain policy") { $0.p10Policy() }
            pocRow("MAC-P11", "Record signing identity") { $0.p11Signing() }
            VStack(alignment: .leading, spacing: 8) {
                resultRow("MAC-P12")
                Button("Delete PoC items only") {
                    Task {
                        let before = await model.vaultKeyPresence()
                        let store = BiometricKeyStore()
                        let header = try? LocalHeader.read(from: model.engine.vaultURL)
                        let harness = poc
                        await model.runPoC {
                            harness?.p12Cleanup(vaultKeyPresenceBefore: before) {
                                guard let h = header else { return .missing }
                                return store.presence(vaultID: h.vaultID, generation: h.keyGeneration)
                            }
                        }
                        reload()
                    }
                }
            }
        } header: {
            Text("Milestone 1 — Touch ID / Keychain tests (MAC-P01…P12)")
        }
    }

    private func reload() { results = poc.map { p in SecurityProofOfConcept.catalogue.compactMap { p.results[$0.id] } } ?? [] }

    private func runPoC(_ work: @escaping (SecurityProofOfConcept) -> Void) {
        guard let poc else { return }
        Task {
            await model.runPoC { work(poc) }
            reload()
        }
    }

    private func pocRow(_ id: String, _ title: String, _ work: @escaping (SecurityProofOfConcept) -> Void) -> some View {
        AdaptiveStack(spacing: 10) {
            resultRow(id)
            Spacer(minLength: 0)
            Button(title) { runPoC(work) }.disabled(model.busy).fixedSize()
        }
    }

    @ViewBuilder private func resultRow(_ id: String) -> some View {
        let entry = SecurityProofOfConcept.catalogue.first { $0.id == id }
        let result = results.first { $0.testID == id }
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(id).font(.system(.body, design: .monospaced).weight(.semibold))
                badge(result?.outcome ?? .notRun)
            }
            Text(entry?.title ?? "").font(.caption).fixedSize(horizontal: false, vertical: true)
            if let r = result {
                Text(r.detail).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func badge(_ o: SecurityProofOfConcept.Outcome) -> some View {
        let (text, color): (String, Color) = {
            switch o {
            case .pass: return ("PASS", .green)
            case .fail: return ("FAIL", .red)
            case .manual: return ("CHECK", .orange)
            case .notRun: return ("not run", .secondary)
            }
        }()
        return Text(text).font(.caption.weight(.bold)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .overlay(Capsule().stroke(color.opacity(0.6)))
    }
    #endif
}

/// A stepper whose label sits above the − / + control at accessibility text
/// sizes, so a long label never gets squeezed into a narrow column beside it.
struct AdaptiveStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int) {
        self.title = title; self._value = value; self.range = range; self.step = step
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Stepper(title, value: $value, in: range, step: step).labelsHidden()
            }
        } else {
            Stepper(title, value: $value, in: range, step: step)
        }
    }
}

extension AuditEvent {
    /// Readable names for the encrypted history.
    static func label(for type: String) -> String {
        switch type {
        case "vault-created": return "Vault created"
        case "unlock": return "Unlocked"
        case "export": return "Backup exported"
        case "import": return "Backup imported"
        case "purge": return "Deleted permanently"
        case "trash-expired": return "Old Trash items removed"
        case "key-rotated": return "Vault key rotated"
        case "settings-changed": return "Settings changed"
        case "recovery-drill": return "Recovery drill"
        case "restored-from-backup": return "Restored from backup"
        case "fingerprint-recovery-on": return "Fingerprint-change protection turned on"
        case "fingerprint-change-noticed": return "Fingerprint / Face ID change noticed"
        case "fingerprint-change-confirmed": return "Change confirmed with recovery phrase"
        default: return type
        }
    }
}
