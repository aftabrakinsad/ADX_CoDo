import SecretVaultCore
import SwiftUI

struct ExportSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var phraseText = ""
    @State private var prepared: PreparedExport?
    @State private var showExporter = false

    private var defaultName: String {
        "Secret Vault Backup \(ISO8601DateFormatter().string(from: Date()).prefix(10))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The backup contains every item, including Trash, encrypted with your recovery phrase (Argon2id + AES-256-GCM). It opens on any device running Secret Vault, without this \(Platform.deviceNoun) or \(model.biometryName).")
                        .fixedSize(horizontal: false, vertical: true)
                    Label {
                        Text("Saving it in iCloud Drive, Dropbox or similar means a copy leaves your devices. It stays encrypted, but its safety then rests entirely on your recovery phrase.")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: { Image(systemName: "icloud.slash") }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                Section("Recovery phrase") {
                    PhraseField(text: $phraseText, prompt: "Re-enter your recovery phrase")
                }
                Section {
                    Text("After saving, the file is read back and decrypted to verify it before the backup reminder clears. Keep at least one copy somewhere other than this \(Platform.deviceNoun).")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.errorMessage != nil { InlineError() }
                    if model.busy { ProgressView("Encrypting…") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Export Backup")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Export…") {
                        guard let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task {
                            if let p = await model.prepareExport(phrase: phrase) {
                                prepared = p
                                model.panelOpen = true
                                showExporter = true
                            }
                        }
                    }
                    .disabled((try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
            .fileExporter(isPresented: $showExporter, document: prepared?.document, contentType: .svBackup,
                          defaultFilename: defaultName) { result in
                model.panelOpen = false
                guard let p = prepared else { return }
                switch result {
                case .success(let url):
                    Task { if await model.confirmExport(p, writtenTo: url) { dismiss() } }
                case .failure(let error):
                    model.errorMessage = "The backup wasn't saved: \(error.localizedDescription)"
                }
            }
        }
        .sheetSize(width: 560, height: 520)
    }
}

struct ImportSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var fileName: String?
    @State private var data: Data?
    @State private var phraseText = ""
    @State private var plan: ImportPlan?
    @State private var decisions: [RecordID: ConflictResolution] = [:]

    var body: some View {
        NavigationStack {
            Form {
                if let plan { preview(plan) } else { chooser }
            }
            .formStyle(.grouped)
            .navigationTitle(plan == nil ? "Import" : "Review")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let plan {
                        Button("Import") {
                            Task { if await model.applyImport(plan, resolutions: decisions) { dismiss() } }
                        }
                        .disabled(plan.conflicts.contains { decisions[$0.id] == nil } || model.busy)
                    } else {
                        Button("Preview") {
                            guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                            Task { plan = await model.planImport(data: data, phrase: phrase) }
                        }
                        .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                    }
                }
            }
        }
        .sheetSize(width: 640, height: 620)
        .onAppear {
            #if DEBUG
            if plan == nil, let p = model.demoPlan { plan = p }
            #endif
        }
    }

    @ViewBuilder private var chooser: some View {
        Section {
            Text("Merge items from a backup into this vault. You'll see every change first, and nothing already here is overwritten without your decision.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section {
            BackupFilePicker(data: $data, fileName: $fileName)
            PhraseField(text: $phraseText, prompt: "The backup's recovery phrase")
        }
        if model.errorMessage != nil || model.busy {
            Section {
                InlineError()
                if model.busy { ProgressView("Decrypting backup…") }
            }
        }
    }

    @ViewBuilder private func preview(_ plan: ImportPlan) -> some View {
        let conflicts = plan.conflicts
        Section {
            Text("Backup from \(Format.date(plan.snapshot.exportedAt)) · \(plan.snapshot.records.count) items")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 12) {
                stat("New", plan.newItems.count, .green)
                stat("Identical", plan.identicalItems.count, .secondary)
                stat("Conflicts", conflicts.count, .orange)
                stat("Only here (kept)", plan.localOnlyCount, .secondary)
            }
        }
        if !conflicts.isEmpty {
            Section {
                ForEach(conflicts) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.local?.title ?? item.incoming.title).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.hints.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Picker("Keep", selection: Binding(get: { decisions[item.id] }, set: { decisions[item.id] = $0 })) {
                            Text("Choose…").tag(ConflictResolution?.none)
                            Text("This \(Platform.deviceNoun)'s version").tag(ConflictResolution?.some(.keepLocal))
                            Text("The backup's version").tag(ConflictResolution?.some(.useImported))
                            Text("Both").tag(ConflictResolution?.some(.keepBoth))
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                AdaptiveStack(spacing: 8) {
                    Text("Conflicts — choose for each")
                    Spacer(minLength: 0)
                    Menu("Decide all") {
                        Button("Keep this \(Platform.deviceNoun)'s versions") { conflicts.forEach { decisions[$0.id] = .keepLocal } }
                        Button("Use the backup's versions") { conflicts.forEach { decisions[$0.id] = .useImported } }
                        Button("Keep both") { conflicts.forEach { decisions[$0.id] = .keepBoth } }
                    }
                    .fixedSize()
                }
            }
        }
        if !plan.newItems.isEmpty {
            Section("Will be added") {
                ForEach(plan.newItems) { item in
                    Label {
                        Text(item.incoming.title + (item.incoming.isTrashed ? " (in Trash)" : ""))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: { Image(systemName: item.incoming.kind.systemImage) }
                }
            }
        }
        if model.errorMessage != nil { Section { InlineError() } }
    }

    private func stat(_ label: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(.title3.weight(.semibold)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DrillSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var fileName: String?
    @State private var phraseText = ""
    @State private var report: DrillReport?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Check that a backup file opens with your recovery phrase and see how it compares to this vault. Nothing is changed.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    BackupFilePicker(data: $data, fileName: $fileName)
                    PhraseField(text: $phraseText, prompt: "Recovery phrase, typed from your paper copy")
                }
                if let r = report {
                    Section("Result") {
                        Label {
                            Text(r.isCurrent ? "This backup matches the vault exactly." : "The backup opens, but it is not up to date.")
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: r.isCurrent ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        }
                        .foregroundStyle(r.isCurrent ? .green : .orange)
                        LabeledContent("Backup made", value: Format.date(r.backupExportedAt))
                        LabeledContent("Items in backup", value: "\(r.backupItemCount)")
                        LabeledContent("Matching", value: "\(r.matching)")
                        LabeledContent("Different", value: "\(r.differing)")
                        LabeledContent("Only in vault (would be lost)", value: "\(r.onlyInVault)")
                        LabeledContent("Only in backup", value: "\(r.onlyInBackup)")
                    }
                }
                Section {
                    Text("For a full drill, also restore the backup on another device (docs/guides/recovery-runbook.md).")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.errorMessage != nil { InlineError() }
                    if model.busy { ProgressView("Decrypting…") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Recovery Drill")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Run Drill") {
                        guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task { report = await model.recoveryDrill(data: data, phrase: phrase) }
                    }
                    .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
        }
        .sheetSize(width: 580, height: 560)
    }
}
