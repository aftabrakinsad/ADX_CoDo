import SecretVaultApple
import SecretVaultCore
import SwiftUI

enum ActiveSheet: Identifiable {
    case edit(VaultRecord, isNew: Bool)
    case export, importBackup, settings, drill, diagnostics

    var id: String {
        switch self {
        case .edit(let r, _): return "edit-\(r.id)"
        case .export: return "export"
        case .importBackup: return "import"
        case .settings: return "settings"
        case .drill: return "drill"
        case .diagnostics: return "diagnostics"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @State private var sheet: ActiveSheet?

    var body: some View {
        NavigationSplitView {
            Sidebar(sheet: $sheet)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } content: {
            ItemList()
                .navigationSplitViewColumnWidth(min: 240, ideal: 280)
                .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search titles, tags, users")
        } detail: {
            if let id = model.selection, let record = model.records.first(where: { $0.id == id }) {
                RecordDetail(record: record, sheet: $sheet)
            } else {
                Text("Select an item").foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.manifest?.hasUnbackedChanges == true, !model.records.isEmpty {
                BackupBanner { sheet = .export }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(SecretKind.allCases) { kind in
                        Button { newItem(kind) } label: { Label(kind.displayName, systemImage: kind.systemImage) }
                    }
                } label: { Label("New Item", systemImage: "plus") }
            }
            ToolbarItem {
                Button { model.lock() } label: { Label("Lock", systemImage: "lock") }
                    .help("Lock now (⌃⌘L)")
            }
        }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .edit(let r, let isNew): RecordEditor(original: r, isNew: isNew)
                case .export: ExportSheet()
                case .importBackup: ImportSheet()
                case .settings: SettingsSheet(sheet: $sheet)
                case .drill: DrillSheet()
                case .diagnostics: DiagnosticsSheet()
                }
            }
            .modifier(SheetTracking())
            .environmentObject(model)
        }
    }

    private func newItem(_ kind: SecretKind) {
        Task {
            if let r = await model.newRecord(kind: kind) { sheet = .edit(r, isNew: true) }
        }
    }
}

struct BackupBanner: View {
    let export: () -> Void
    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.arrow.circlepath")
            Text("Some changes aren't in an encrypted backup yet. If this Mac is lost, they're gone.")
            Spacer()
            Button("Export Backup…", action: export)
        }
        .font(.callout)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color.orange.opacity(0.15))
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @Binding var sheet: ActiveSheet?

    var body: some View {
        List(selection: Binding<SidebarFilter?>(get: { model.filter }, set: { model.filter = $0 ?? .all })) {
            Section("Vault") {
                row(.all, "All Items", "tray.full", model.records.filter { !$0.isTrashed }.count)
                ForEach(SecretKind.allCases) { k in row(.kind(k), k.displayName, k.systemImage, model.count(k)) }
            }
            if !model.allTags.isEmpty {
                Section("Tags") {
                    ForEach(model.allTags, id: \.self) { t in row(.tag(t), t, "tag", nil) }
                }
            }
            Section {
                row(.trash, "Trash", "trash", model.trashCount)
            }
            Section("Backup") {
                Button { sheet = .export } label: { Label("Export Backup…", systemImage: "square.and.arrow.up") }
                Button { sheet = .importBackup } label: { Label("Import Backup…", systemImage: "square.and.arrow.down") }
                Button { sheet = .drill } label: { Label("Recovery Drill…", systemImage: "checkmark.shield") }
                if let m = model.manifest {
                    Text(m.lastExport.map { "Last export \(Self.date($0.at))" } ?? "Never exported")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Button { sheet = .settings } label: { Label("Settings…", systemImage: "gearshape") }
            }
        }
        .listStyle(.sidebar)
        .buttonStyle(.plain)
    }

    private func row(_ f: SidebarFilter, _ title: String, _ icon: String, _ count: Int?) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            if let count, count > 0 { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
        }
        .tag(f)
    }

    static func date(_ ms: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(ms) / 1000).formatted(date: .abbreviated, time: .shortened)
    }
}

struct ItemList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let items = model.visibleRecords
        List(selection: $model.selection) {
            ForEach(items) { r in
                HStack(spacing: 10) {
                    Image(systemName: r.kind.systemImage).frame(width: 20).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).lineLimit(1)
                        Text(subtitle(r)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .tag(r.id)
            }
        }
        .overlay {
            if items.isEmpty {
                Text(model.filter == .trash ? "Trash is empty" : (model.searchText.isEmpty ? "No items yet — use + to add one" : "No matches"))
                    .foregroundStyle(.secondary)
            }
        }
        .toolbar {
            if model.filter == .trash, model.trashCount > 0 {
                Button("Empty Trash…") { Task { await model.emptyTrash() } }
            }
        }
    }

    private func subtitle(_ r: VaultRecord) -> String {
        if let d = r.deletedAt {
            let days = max(0, VaultSettings.trashRetentionDays - Int((Clock.nowMillis() - d) / 86_400_000))
            return "Deleted · removed in \(days) day\(days == 1 ? "" : "s")"
        }
        switch r.payload {
        case let .password(u, _, w): return [u, w].filter { !$0.isEmpty }.joined(separator: " · ")
        case let .apiKey(p, _, e): return [p, e].filter { !$0.isEmpty }.joined(separator: " · ")
        case let .recoveryCodes(codes): return "\(codes.filter { !$0.used }.count) of \(codes.count) unused"
        case let .totp(_, i, a): return [i, a].filter { !$0.isEmpty }.joined(separator: " · ")
        case .sshPrivateKey: return "SSH private key"
        case .secureNote: return "Secure note"
        }
    }
}

// MARK: - Detail

struct RecordDetail: View {
    @EnvironmentObject var model: AppModel
    let record: VaultRecord
    @Binding var sheet: ActiveSheet?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Label(record.title, systemImage: record.kind.systemImage).font(.title2.weight(.semibold))
                    Spacer()
                    if record.isTrashed {
                        Button("Restore") { Task { await model.restoreFromTrash(record.id) } }
                        Button("Delete Permanently…", role: .destructive) { Task { await model.purge(record.id) } }
                    } else {
                        Button("Edit") { sheet = .edit(record, isNew: false) }
                        Button(role: .destructive) { Task { await model.moveToTrash(record.id) } } label: { Image(systemName: "trash") }
                            .help("Move to Trash")
                    }
                }
                payload
                if !record.customFields.isEmpty {
                    GroupBox("Custom fields") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(record.customFields) { f in
                                SecretRow(label: f.label, value: f.value, concealed: f.concealed,
                                          revealKey: "\(record.id)/field/\(f.id)")
                            }
                        }.padding(6)
                    }
                }
                if !record.notes.isEmpty {
                    GroupBox("Notes") { Text(record.notes).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(6) }
                }
                if !record.tags.isEmpty {
                    HStack { ForEach(record.tags, id: \.self) { Text($0).padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary, in: Capsule()) } }
                }
                ForEach(RecordValidator.warnings(record), id: \.self) { w in
                    Label(w, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
                Text("Created \(Sidebar.date(record.createdAt)) · Updated \(Sidebar.date(record.updatedAt)) · Revision \(record.revision)")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var payload: some View {
        switch record.payload {
        case let .password(username, password, website):
            fields {
                if !username.isEmpty { SecretRow(label: "Username", value: username, concealed: false, revealKey: "") }
                SecretRow(label: "Password", value: password, concealed: true, revealKey: "\(record.id)/password")
                if !website.isEmpty { SecretRow(label: "Website", value: website, concealed: false, revealKey: "") }
            }
        case let .apiKey(provider, key, environment):
            fields {
                if !provider.isEmpty { SecretRow(label: "Provider", value: provider, concealed: false, revealKey: "") }
                SecretRow(label: "Key", value: key, concealed: true, revealKey: "\(record.id)/key", monospaced: true)
                if !environment.isEmpty { SecretRow(label: "Environment", value: environment, concealed: false, revealKey: "") }
            }
        case let .recoveryCodes(codes):
            RecoveryCodesView(record: record, codes: codes)
        case let .sshPrivateKey(keyText, publicKey):
            fields {
                SecretRow(label: "Private key", value: keyText, concealed: true, revealKey: "\(record.id)/ssh", monospaced: true, multiline: true)
                if !publicKey.isEmpty { SecretRow(label: "Public key", value: publicKey, concealed: false, revealKey: "", monospaced: true) }
            }
        case let .secureNote(content):
            fields { SecretRow(label: "Note", value: content, concealed: true, revealKey: "\(record.id)/note", multiline: true) }
        case let .totp(params, issuer, account):
            TOTPView(record: record, params: params, issuer: issuer, account: account)
        }
    }

    private func fields<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        GroupBox { VStack(alignment: .leading, spacing: 12) { c() }.padding(6).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

/// One value with reveal (Touch ID, auto-hides after 30 s) and copy.
struct SecretRow: View {
    @EnvironmentObject var model: AppModel
    let label: String
    let value: String
    let concealed: Bool
    let revealKey: String
    var monospaced = false
    var multiline = false

    var body: some View {
        let shown = !concealed || model.isRevealed(revealKey)
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .top) {
                Group {
                    if !shown {
                        Text(String(repeating: "•", count: 12))
                    } else if concealed {
                        Text(value)   // no text selection for secrets: copying goes through the clipboard policy
                    } else {
                        Text(value).textSelection(.enabled)
                    }
                }
                .font(monospaced || multiline ? .system(.body, design: .monospaced) : .body)
                .lineLimit(multiline ? nil : 3)
                Spacer()
                if concealed {
                    Button(shown ? "Hide" : "Reveal") {
                        if shown { model.hide(revealKey) } else { Task { await model.reveal(revealKey) } }
                    }
                }
                Button { Task { await model.copy(value, label: label) } } label: { Image(systemName: "doc.on.doc") }
                    .help("Copy \(label)")
            }
        }
    }
}

struct RecoveryCodesView: View {
    @EnvironmentObject var model: AppModel
    let record: VaultRecord
    let codes: [RecoveryCode]

    var body: some View {
        let key = "\(record.id)/codes"
        let shown = model.isRevealed(key)
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(codes.filter { !$0.used }.count) of \(codes.count) codes unused").foregroundStyle(.secondary)
                    Spacer()
                    Button(shown ? "Hide" : "Reveal") { if shown { model.hide(key) } else { Task { await model.reveal(key) } } }
                }
                ForEach(codes) { c in
                    HStack {
                        Toggle(isOn: Binding(get: { c.used }, set: { _ in
                            Task { await model.toggleRecoveryCode(record.id, codeID: c.id) }
                        })) { EmptyView() }
                        .toggleStyle(.checkbox)
                        .disabled(record.isTrashed)
                        Text(shown ? c.value : String(repeating: "•", count: 10))
                            .font(.system(.body, design: .monospaced))
                            .strikethrough(c.used)
                            .foregroundStyle(c.used ? .secondary : .primary)
                        Spacer()
                        if shown && !c.used {
                            Button { Task { await model.copy(c.value, label: "Recovery code") } } label: { Image(systemName: "doc.on.doc") }
                        }
                    }
                }
            }
            .padding(6)
        }
    }
}

struct TOTPView: View {
    @EnvironmentObject var model: AppModel
    let record: VaultRecord
    let params: TOTPParameters
    let issuer: String
    let account: String

    var body: some View {
        let key = "\(record.id)/totp"
        let shown = model.isRevealed(key)
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                if !issuer.isEmpty || !account.isEmpty {
                    Text([issuer, account].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let t = Int64(ctx.date.timeIntervalSince1970)
                    let code = (try? TOTP.code(params, unixTime: t)) ?? "------"
                    let remaining = TOTP.secondsRemaining(period: params.period, unixTime: t)
                    HStack(spacing: 14) {
                        Text(shown ? grouped(code) : String(repeating: "•", count: params.digits))
                            .font(.system(size: 30, weight: .medium, design: .monospaced))
                        ProgressView(value: Double(remaining), total: Double(params.period))
                            .progressViewStyle(.circular).controlSize(.small)
                        Text("\(remaining)s").monospacedDigit().foregroundStyle(.secondary)
                        Spacer()
                        Button(shown ? "Hide" : "Show code") { if shown { model.hide(key) } else { Task { await model.reveal(key) } } }
                        if shown {
                            Button { Task { await model.copy(code, label: "Code") } } label: { Image(systemName: "doc.on.doc") }
                        }
                    }
                }
                Text("\(params.algorithm.rawValue) · \(params.digits) digits · \(params.period)s. Codes depend on this Mac's clock.")
                    .font(.caption).foregroundStyle(.secondary)
                SecretRow(label: "Setup key (Base32)", value: Base32.encode(params.secret), concealed: true,
                          revealKey: "\(record.id)/totp-seed", monospaced: true)
            }
            .padding(6)
        }
    }

    private func grouped(_ code: String) -> String {
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<mid]) \(code[mid...])"
    }
}
