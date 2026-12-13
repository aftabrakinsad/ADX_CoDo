import SecretVaultApple
import SecretVaultCore
import SwiftUI

struct SettingsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var sheet: ActiveSheet?
    @State private var s = VaultSettings()
    @State private var confirmDelete = false
    @State private var deleteText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Settings").font(.title2.weight(.semibold)).padding([.top, .horizontal], 20)
            Form {
                Section("Locking") {
                    Stepper("Lock after \(s.idleTimeoutSeconds) seconds idle", value: $s.idleTimeoutSeconds,
                            in: VaultSettings.idleTimeoutRange, step: 15)
                    Text("The vault also locks immediately when you switch apps, hide or minimise it, or your Mac sleeps or locks.")
                        .font(.caption).foregroundStyle(.secondary)
                    Stepper(s.revealGraceSeconds == 0 ? "Touch ID for every reveal or copy"
                                                      : "Reuse Touch ID for reveals and copies for \(s.revealGraceSeconds)s",
                            value: $s.revealGraceSeconds, in: VaultSettings.revealGraceRange, step: 15)
                    Text("Export, permanent deletion, settings and key rotation always ask for Touch ID.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Clipboard") {
                    Toggle("Allow copying secrets on this Mac", isOn: $s.macClipboardEnabled)
                    if s.macClipboardEnabled {
                        Label("macOS Universal Clipboard can send anything you copy to your other nearby Apple devices signed in to the same Apple Account. Secret Vault can't prevent that for a single copy. Turn Handoff off in System Settings → General → AirDrop & Handoff if that matters to you.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                        Stepper("Clear after \(s.clipboardClearSeconds) seconds", value: $s.clipboardClearSeconds,
                                in: VaultSettings.clipboardClearRange, step: 5)
                        Text("Cleared only if the clipboard still holds the copied secret.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Keys and recovery") {
                    Button("Rotate vault key…") { Task { await model.rotateKey() } }
                    Text("Re-encrypts everything under a new random key and replaces the Keychain item. Your recovery phrase and existing backups keep working.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let d = model.manifest?.lastVerifiedDrillAt {
                        Text("Last recovery drill: \(Sidebar.date(d))").font(.caption)
                    } else {
                        Text("No recovery drill yet. Run one from the sidebar.").font(.caption).foregroundStyle(.orange)
                    }
                }
                Section("Diagnostics") {
                    Button("Security diagnostics and Touch ID tests…") { sheet = .diagnostics }
                }
                Section("Danger zone") {
                    Button("Delete this vault…", role: .destructive) { confirmDelete = true }
                    if confirmDelete {
                        Text("This deletes the vault file and its Touch ID key on this Mac. Backup files you exported are not affected. Type DELETE to confirm.")
                            .font(.caption)
                        HStack {
                            TextField("DELETE", text: $deleteText).frame(width: 120)
                            Button("Delete Vault", role: .destructive) {
                                Task {
                                    await model.destroyVault()
                                    if model.state == .noVault { dismiss() }
                                }
                            }
                            .disabled(deleteText != "DELETE")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            VStack {
                InlineError()
                HStack {
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Save Settings") {
                        Task { if await model.updateSettings(s) { dismiss() } }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(s == model.manifest?.settings || model.busy)
                }
            }
            .padding(20)
        }
        .frame(width: 600, height: 640)
        .onAppear { if let current = model.manifest?.settings { s = current } }
    }
}

struct DiagnosticsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var diag: AppModel.Diagnostics?
    @State private var poc: SecurityProofOfConcept?
    @State private var results: [SecurityProofOfConcept.Result] = []
    @State private var consentP07 = false
    @State private var p06Shown = false
    @State private var p06Released = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Security diagnostics").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            Form {
                if let d = diag {
                    Section("This installation (no secrets shown)") {
                        row("App version", d.appVersion)
                        row("Signing team", d.signing.teamIdentifier ?? "not team-signed")
                        row("Biometrics", d.biometry.available ? d.biometry.kind : "unavailable — \(d.biometry.problem ?? "")")
                        row("Vault file", d.vaultExists ? d.vaultPath : "none")
                        row("File permissions", d.permissions)
                        row("Excluded from Time Machine/iCloud backup", d.excludedFromBackup)
                        row("Vault key in Keychain", d.keyPresence)
                        if let m = model.manifest {
                            row("Content revision", "\(m.revision)")
                            row("Items", "\(m.entries.count)")
                            row("Unbacked changes", m.hasUnbackedChanges ? "yes" : "no")
                        }
                    }
                }
                if let m = model.manifest, !m.events.isEmpty {
                    Section("Recent activity (encrypted log, last \(min(m.events.count, 20)))") {
                        ForEach(Array(m.events.suffix(20).reversed().enumerated()), id: \.offset) { _, e in
                            row(Sidebar.date(e.at), e.type)
                        }
                    }
                }
                Section("Milestone 1 — Touch ID / Keychain proof of concept (MAC-P01…P12)") {
                    Text("These tests use a separate synthetic key, never your vault key. Run them in order. Results are saved to poc-evidence.json in the vault folder (no key material).")
                        .font(.caption).foregroundStyle(.secondary)
                    pocButton("MAC-P01", "Run preflight") { $0.p01Preflight() }
                    pocButton("MAC-P02", "Create test key") { $0.p02Create() }
                    pocButton("MAC-P03", "Read with Touch ID") { $0.p03AuthorisedRead() }
                    pocButton("MAC-P04", "Read, then press Cancel") { $0.p04Cancellation() }
                    pocButton("MAC-P05", "Read with a wrong finger") { $0.p05Failure() }
                    VStack(alignment: .leading) {
                        resultRow("MAC-P06")
                        Toggle("The prompt offered a password option", isOn: $p06Shown)
                        Toggle("Entering the Mac password released the key", isOn: $p06Released)
                        Button("Record MAC-P06") { poc?.p06PasswordFallback(observedPasswordOption: p06Shown, passwordReleasedKey: p06Released); reload() }
                    }
                    VStack(alignment: .leading) {
                        resultRow("MAC-P07")
                        Text("Destructive: changing fingerprints also invalidates Touch ID-bound items of OTHER apps and THIS vault's key. Export a verified backup first.")
                            .font(.caption).foregroundStyle(.red)
                        Toggle("I exported a verified backup and consent to changing my Touch ID enrollment", isOn: $consentP07)
                        Button("I changed enrollment — check now") { runPoC { $0.p07AfterEnrollmentChange() } }
                            .disabled(!consentP07)
                    }
                    VStack(alignment: .leading) {
                        resultRow("MAC-P08")
                        HStack {
                            Button("Read twice") { runPoC { try? $0.p08ReadTwice() } }
                            Button("Both prompted") { poc?.p08NoReuse(promptedTwice: true); reload() }
                            Button("Second did not prompt") { poc?.p08NoReuse(promptedTwice: false); reload() }
                        }
                    }
                    pocButton("MAC-P09", "Read after restart/logout") { $0.p09AfterRestart() }
                    pocButton("MAC-P10", "Inspect Keychain policy") { $0.p10Policy() }
                    pocButton("MAC-P11", "Record signing identity") { $0.p11Signing() }
                    VStack(alignment: .leading) {
                        resultRow("MAC-P12")
                        Button("Delete PoC items only") {
                            Task {
                                let before = await model.vaultKeyPresence()
                                let store = BiometricKeyStore()
                                let header = try? LocalHeader.read(from: model.engine.vaultURL)
                                await model.runPoC {
                                    poc?.p12Cleanup(vaultKeyPresenceBefore: before) {
                                        guard let h = header else { return .missing }
                                        return store.presence(vaultID: h.vaultID, generation: h.keyGeneration)
                                    }
                                }
                                reload()
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 720, height: 720)
        .task {
            diag = await model.diagnostics()
            poc = SecurityProofOfConcept(evidenceURL: model.vaultDirectory.appendingPathComponent("poc-evidence.json"))
            reload()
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

    private func pocButton(_ id: String, _ title: String, _ work: @escaping (SecurityProofOfConcept) -> Void) -> some View {
        HStack {
            resultRow(id)
            Spacer()
            Button(title) { runPoC(work) }.disabled(model.busy)
        }
    }

    @ViewBuilder private func resultRow(_ id: String) -> some View {
        let entry = SecurityProofOfConcept.catalogue.first { $0.id == id }
        let result = results.first { $0.testID == id }
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(id).font(.system(.body, design: .monospaced).weight(.semibold))
                badge(result?.outcome ?? .notRun)
            }
            Text(entry?.title ?? "").font(.caption)
            if let r = result { Text(r.detail).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled) }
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

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}
