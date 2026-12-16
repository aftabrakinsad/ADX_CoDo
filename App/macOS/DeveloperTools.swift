import SecretVaultApple
import SecretVaultCore
import SwiftUI

/// Developer Tools (macOS): the Touch ID / Keychain self-tests from the original Milestone 1
/// plan. Kept apart from Security Diagnostics and opened only after a fresh Touch ID check.
/// The tests use a separate synthetic key, never the vault key.
struct DeveloperToolsSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var poc: SecurityProofOfConcept?
    @State private var results: [SecurityProofOfConcept.Result] = []
    @State private var consentP07 = false
    @State private var p06Shown = false
    @State private var p06Released = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("For testing the app's protections. Nothing here is needed to use your vault.",
                          systemImage: "hammer")
                        .fixedSize(horizontal: false, vertical: true)
                }
                pocSection
            }
            .formStyle(.grouped)
            .navigationTitle("Developer Tools")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheetSize(width: 720, height: 720)
        .task {
            poc = SecurityProofOfConcept(evidenceURL: model.vaultDirectory.appendingPathComponent("poc-evidence.json"))
            reload()
        }
    }

    @ViewBuilder private var pocSection: some View {
        Section {
            Text("These tests use a separate synthetic key, never your vault key. Press Start over, then run them in order. Results are saved to poc-evidence.json in the vault folder (no key material).")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("P05 needs a finger that is NOT enrolled in Touch ID (or a knuckle). P07 is destructive and P09 only means something after a restart or log out.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Start over") { runPoC { $0.startOver() } }
                .disabled(model.busy)
            pocRow("MAC-P01", "Run preflight") { $0.p01Preflight() }
            pocRow("MAC-P02", "Create test key") { $0.p02Create() }
            pocRow("MAC-P03", "Read with Touch ID") { $0.p03AuthorisedRead() }
            pocRow("MAC-P04", "Read, then press Cancel") { $0.p04Cancellation() }
            pocRow("MAC-P05", "Read with a wrong finger") { $0.p05Failure() }
            VStack(alignment: .leading, spacing: 8) {
                resultRow("MAC-P06")
                Text("Press Show prompt and look at the Touch ID request. If it has a \"Use Password…\" option, try your Mac password. Then tick only what actually happened.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Show prompt") { runPoC { $0.p06ShowPrompt() } }.disabled(model.busy)
                Toggle("The prompt offered a password option", isOn: $p06Shown)
                    .onChange(of: p06Shown) { _, shown in if !shown { p06Released = false } }
                Toggle("Entering the Mac password released the key", isOn: $p06Released)
                    .disabled(!p06Shown)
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
            Text("Touch ID / Keychain self-tests (MAC-P01…P12)")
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
}
