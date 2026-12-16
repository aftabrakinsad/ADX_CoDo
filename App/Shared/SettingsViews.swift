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

                #if os(macOS)
                Section {
                    Button("Developer tools…") { Task { await model.openDeveloperTools() } }
                    Text("Self-tests for Touch ID and the Keychain. They use a separate test key, never your vault key. Asks for \(model.biometryName) every time.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: { Text("Developer") }
                #endif

                Section {
                    NavigationLink("About & Legal") { AboutLegalView() }
                    Text("Version \(AppInfo.version) · privacy, licence and credits.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: { Text("About") }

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
        }
    }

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
