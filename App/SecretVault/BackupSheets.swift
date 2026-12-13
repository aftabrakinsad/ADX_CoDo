import SecretVaultCore
import SwiftUI

struct ExportSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var phraseText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export encrypted backup").font(.title2.weight(.semibold))
            Text("The backup contains every item, including Trash, encrypted with your recovery phrase (Argon2id + AES-256-GCM). It opens on any Mac running Secret Vault, without this Mac or Touch ID.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Label("Saving it in iCloud Drive, Dropbox or similar means a copy leaves your devices. It stays encrypted, but its safety then rests entirely on your recovery phrase.", systemImage: "icloud.slash")
                .font(.callout)
            PhraseField(text: $phraseText, prompt: "Re-enter your recovery phrase")
            InlineError()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button("Choose Location & Export…") {
                    guard let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                    Task {
                        if await model.exportBackup(phrase: phrase) { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled((try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
            }
            Text("After writing, the file is read back and decrypted to verify it before the backup reminder clears. Keep at least one copy somewhere other than this Mac.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 560)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from backup").font(.title2.weight(.semibold))
            if let plan {
                preview(plan)
            } else {
                Text("Merge items from a backup into this vault. You'll see every change first, and nothing that already exists here is overwritten without your decision.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Choose backup file…") {
                        if let url = model.chooseBackupFile(), let d = model.readBackupFile(url) {
                            fileName = url.lastPathComponent
                            data = d
                        }
                    }
                    if let fileName { Text(fileName).foregroundStyle(.secondary).lineLimit(1) }
                }
                PhraseField(text: $phraseText, prompt: "The backup's recovery phrase")
                InlineError()
                HStack {
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                    Button("Preview Changes") {
                        guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task { plan = await model.planImport(data: data, phrase: phrase) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
        }
        .padding(24)
        .frame(width: 640, height: plan == nil ? nil : 560)
    }

    @ViewBuilder private func preview(_ plan: ImportPlan) -> some View {
        let conflicts = plan.conflicts
        Text("Backup from \(Sidebar.date(plan.snapshot.exportedAt)) · \(plan.snapshot.records.count) items")
            .foregroundStyle(.secondary)
        HStack(spacing: 18) {
            stat("New", plan.newItems.count, .green)
            stat("Already identical", plan.identicalItems.count, .secondary)
            stat("Conflicts", conflicts.count, .orange)
            stat("Only on this Mac (kept)", plan.localOnlyCount, .secondary)
        }
        List {
            if !plan.newItems.isEmpty {
                Section("Will be added") {
                    ForEach(plan.newItems) { item in
                        Label(item.incoming.title + (item.incoming.isTrashed ? " (in Trash)" : ""), systemImage: item.incoming.kind.systemImage)
                    }
                }
            }
            if !conflicts.isEmpty {
                Section("Conflicts — choose for each") {
                    ForEach(conflicts) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.local?.title ?? item.incoming.title).font(.headline)
                            Text(item.hints.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            Picker("", selection: Binding(get: { decisions[item.id] }, set: { decisions[item.id] = $0 })) {
                                Text("Choose…").tag(ConflictResolution?.none)
                                Text("Keep this Mac's version").tag(ConflictResolution?.some(.keepLocal))
                                Text("Use the backup's version").tag(ConflictResolution?.some(.useImported))
                                Text("Keep both").tag(ConflictResolution?.some(.keepBoth))
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .frame(minHeight: 260)
        InlineError()
        HStack {
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            if !conflicts.isEmpty {
                Menu("Decide all") {
                    Button("Keep this Mac's versions") { conflicts.forEach { decisions[$0.id] = .keepLocal } }
                    Button("Use the backup's versions") { conflicts.forEach { decisions[$0.id] = .useImported } }
                    Button("Keep both") { conflicts.forEach { decisions[$0.id] = .keepBoth } }
                }
                .fixedSize()
            }
            Spacer()
            Button("Import") {
                Task {
                    if await model.applyImport(plan, resolutions: decisions) { dismiss() }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(conflicts.contains { decisions[$0.id] == nil } || model.busy)
        }
    }

    private func stat(_ label: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading) {
            Text("\(n)").font(.title3.weight(.semibold)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Recovery drill").font(.title2.weight(.semibold))
            Text("Check that a backup file opens with your recovery phrase and see how it compares to this vault. Nothing is changed.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Choose backup file…") {
                    if let url = model.chooseBackupFile(), let d = model.readBackupFile(url) {
                        data = d; fileName = url.lastPathComponent; report = nil
                    }
                }
                if let fileName { Text(fileName).foregroundStyle(.secondary).lineLimit(1) }
            }
            PhraseField(text: $phraseText, prompt: "Recovery phrase, typed from your paper copy")
            InlineError()
            if let r = report {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(r.isCurrent ? "This backup matches the vault exactly." : "The backup opens, but it is not up to date.",
                              systemImage: r.isCurrent ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(r.isCurrent ? .green : .orange)
                        Text("Backup made \(Sidebar.date(r.backupExportedAt)) with \(r.backupItemCount) items.")
                        Text("Matching: \(r.matching) · Different: \(r.differing) · Only in vault (would be lost): \(r.onlyInVault) · Only in backup: \(r.onlyInBackup)")
                            .font(.callout)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
            }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button("Run Drill") {
                    guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                    Task { report = await model.recoveryDrill(data: data, phrase: phrase) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
            }
            Text("For a full drill, also restore the backup on another Mac (docs/guides/recovery-runbook.md).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 580)
    }
}
