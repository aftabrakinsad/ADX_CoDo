import SecretVaultApple
import SecretVaultCore
import SwiftUI

struct MainView: View {
    @EnvironmentObject var model: AppModel
    /// Mac: three columns (sidebar, list, detail). iPhone/iPad: two columns (list, detail) with the
    /// sidebar's contents in a Vault menu — iPadOS overlays a third column in portrait, which overlaps.
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var compactColumn: NavigationSplitViewColumn

    init(initialCompactColumn: NavigationSplitViewColumn = .content) {
        _compactColumn = State(initialValue: initialCompactColumn)
    }

    var body: some View {
        split
            .sheet(item: $model.sheet) { s in
                Group {
                    switch s {
                    case .edit(let r, let isNew): RecordEditor(original: r, isNew: isNew)
                    case .export: ExportSheet()
                    case .importBackup: ImportSheet()
                    case .settings: SettingsSheet()
                    case .drill: DrillSheet()
                    case .diagnostics: DiagnosticsSheet()
                    case .enableRelink: EnableRelinkSheet()
                    case .about: AboutLegalView(standalone: true)
                    case .developerTools:
                        #if os(macOS)
                        DeveloperToolsSheet()
                        #else
                        EmptyView()
                        #endif
                    }
                }
                .modifier(SheetTracking())
                .authPromptHost(inSheet: true)
                .environmentObject(model)
            }
            .onChange(of: model.selection) { _, sel in
                if sel != nil { compactColumn = .detail }
            }
    }

    @ViewBuilder private var split: some View {
        #if os(macOS)
        // The Mac window can be anything from 380 pt wide to a full display, so the layout follows
        // the width instead of squeezing three columns into a small window:
        //   < 620 pt   one column — the list; choosing an item pushes its details (with Back)
        //   < 900 pt   two columns — list and details; filters and actions in the Vault menu
        //   ≥ 900 pt   three columns — sidebar, list, details
        GeometryReader { geo in
            Group {
                if geo.size.width < 620 {
                    NavigationStack {
                        listColumn
                            .toolbar { ToolbarItem(placement: .navigation) { VaultMenu() } }
                            .navigationDestination(item: $model.selection) { id in
                                recordDetail(id)
                            }
                    }
                } else if geo.size.width < 900 {
                    NavigationSplitView {
                        listColumn
                            .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 340)
                            .toolbar { ToolbarItem(placement: .navigation) { VaultMenu() } }
                    } detail: {
                        detail
                    }
                    .navigationSplitViewStyle(.balanced)
                } else {
                    NavigationSplitView(columnVisibility: $columns) {
                        Sidebar()
                            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
                    } content: {
                        listColumn
                            .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 380)
                    } detail: {
                        detail
                    }
                    .navigationSplitViewStyle(.balanced)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        #else
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            ItemList()
                .navigationTitle(model.filterTitle)
                .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 420)
                .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "Search titles, tags, users")
                .toolbar { ToolbarItem(placement: .topBarLeading) { VaultMenu() } }
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        #endif
    }

    #if os(macOS)
    private var listColumn: some View {
        ItemList()
            .navigationTitle(model.filterTitle)
            .searchable(text: $model.searchText, prompt: "Search titles, tags, users")
    }
    #endif

    @ViewBuilder private func recordDetail(_ id: RecordID) -> some View {
        if let record = model.records.first(where: { $0.id == id }) {
            RecordDetail(record: record)
        } else {
            ContentUnavailableView("Item not found", systemImage: "questionmark.square.dashed")
        }
    }

    private var detail: some View {
        NavigationStack {
            if let id = model.selection, let record = model.records.first(where: { $0.id == id }) {
                RecordDetail(record: record)
            } else {
                ContentUnavailableView("Select an item", systemImage: "lock.rectangle.stack",
                                       description: Text("Choose an item to see its details."))
            }
        }
    }
}

/// The sidebar's contents as a menu: used on iPhone/iPad, and on the Mac when the window is too
/// narrow for a sidebar column. Filters, backup actions, settings and lock.
struct VaultMenu: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Menu {
            Picker("Show", selection: $model.filter) {
                Label("All Items (\(model.activeCount))", systemImage: "tray.full").tag(SidebarFilter.all)
                ForEach(SecretKind.allCases) { k in
                    Label("\(k.displayName) (\(model.count(k)))", systemImage: k.systemImage).tag(SidebarFilter.kind(k))
                }
                ForEach(model.allTags, id: \.self) { t in
                    Label(t, systemImage: "tag").tag(SidebarFilter.tag(t))
                }
                Label("Trash (\(model.trashCount))", systemImage: "trash").tag(SidebarFilter.trash)
            }
            .pickerStyle(.inline)
            Section(model.manifest?.lastExport.map { "Backup · last export \(Format.date($0.at))" } ?? "Backup · never exported") {
                Button { model.sheet = .export } label: { Label("Export Backup…", systemImage: "square.and.arrow.up") }
                Button { model.sheet = .importBackup } label: { Label("Import Backup…", systemImage: "square.and.arrow.down") }
                Button { model.sheet = .drill } label: { Label("Recovery Drill…", systemImage: "checkmark.shield") }
            }
            Section {
                Button { model.sheet = .settings } label: { Label("Settings…", systemImage: "gearshape") }
                Button { model.lock() } label: { Label("Lock Now", systemImage: "lock") }
            }
        } label: {
            Label("Vault", systemImage: "line.3.horizontal.decrease.circle")
        }
    }
}

struct NewItemMenu: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Menu {
            ForEach(SecretKind.allCases) { kind in
                Button { model.startNewItem(kind) } label: { Label(kind.displayName, systemImage: kind.systemImage) }
            }
        } label: {
            Label("New Item", systemImage: "plus")
        }
        .help("Add an item")
    }
}

struct BackupBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Not a Label: in a Mac list a Label is kept to one line and the message got cut off.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(.orange)
                Text("Some changes aren't in an encrypted backup yet. If this \(Platform.deviceNoun) is lost, they're gone.")
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.callout)
            Button("Export Backup…") { model.sheet = .export }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

/// Shown until fingerprint-change protection is on (vaults made before ADR-021).
struct RelinkBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "person.badge.key").foregroundStyle(.blue)
                Text("Turn on fingerprint-change protection, so a changed \(model.biometryName) asks for your recovery phrase instead of needing a backup.")
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.callout)
            Button("Turn On…") { model.sheet = .enableRelink }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List(selection: Binding<SidebarFilter?>(get: { model.filter }, set: { model.filter = $0 ?? .all })) {
            Section("Vault") {
                row(.all, "All Items", "tray.full", model.activeCount)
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
                Button { model.sheet = .export } label: { Label("Export Backup…", systemImage: "square.and.arrow.up") }
                Button { model.sheet = .importBackup } label: { Label("Import Backup…", systemImage: "square.and.arrow.down") }
                Button { model.sheet = .drill } label: { Label("Recovery Drill…", systemImage: "checkmark.shield") }
                if let m = model.manifest {
                    Text(m.lastExport.map { "Last export \(Format.date($0.at))" } ?? "Never exported")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Button { model.sheet = .settings } label: { Label("Settings…", systemImage: "gearshape") }
                Button { model.lock() } label: { Label("Lock Now", systemImage: "lock") }
            }
        }
        .listStyle(.sidebar)
        #if os(macOS)
        .buttonStyle(.plain)
        #endif
    }

    private func row(_ f: SidebarFilter, _ title: String, _ icon: String, _ count: Int?) -> some View {
        HStack(spacing: 8) {
            Label(title, systemImage: icon).lineLimit(1)
            Spacer(minLength: 4)
            if let count, count > 0 {
                Text("\(count)").foregroundStyle(.secondary).monospacedDigit().layoutPriority(1)
            }
        }
        .tag(f)
    }
}

enum Format {
    static func date(_ ms: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(ms) / 1000).formatted(date: .abbreviated, time: .shortened)
    }
}

struct ItemList: View {
    @EnvironmentObject var model: AppModel
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 24

    var body: some View {
        let items = model.visibleRecords
        List(selection: $model.selection) {
            if model.manifest?.hasUnbackedChanges == true, model.activeCount > 0, model.filter != .trash {
                Section { BackupBanner() }
            }
            if !model.rebindEnabled, model.filter != .trash {
                Section { RelinkBanner() }
            }
            Section {
                ForEach(items) { r in
                    HStack(spacing: 12) {
                        Image(systemName: r.kind.systemImage)
                            .frame(width: iconWidth)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).lineLimit(2)
                            Text(subtitle(r)).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(r.deletedAt == nil ? 1 : 3).truncationMode(.middle)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(r.id)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView(
                    model.filter == .trash ? "Trash is empty" : (model.searchText.isEmpty ? "No items yet" : "No matches"),
                    systemImage: model.filter == .trash ? "trash" : "tray",
                    description: Text(model.searchText.isEmpty && model.filter != .trash ? "Use + to add your first item." : ""))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { NewItemMenu() }
            if model.filter == .trash, model.trashCount > 0 {
                ToolbarItem {
                    Button("Empty Trash", role: .destructive) { Task { await model.emptyTrash() } }
                }
            }
            #if os(macOS)
            ToolbarItem {
                Button { model.lock() } label: { Label("Lock", systemImage: "lock") }.help("Lock now (⌃⌘L)")
            }
            #endif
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label {
                    Text(record.title).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: record.kind.systemImage).foregroundStyle(.secondary)
                }
                if record.isTrashed {
                    Label("In Trash. Restore it to use it again.", systemImage: "trash").foregroundStyle(.secondary)
                }
                payload
                if !record.customFields.isEmpty {
                    GroupBox("Custom fields") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(record.customFields) { f in
                                SecretRow(label: f.label, value: f.value, concealed: f.concealed,
                                          revealKey: "\(record.id)/field/\(f.id)")
                            }
                        }
                        .padding(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if !record.notes.isEmpty {
                    GroupBox("Notes") {
                        Text(record.notes)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                    }
                }
                if !record.tags.isEmpty { TagCloud(tags: record.tags) }
                ForEach(RecordValidator.warnings(record), id: \.self) { w in
                    Label { Text(w).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "info.circle") }
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Created \(Format.date(record.createdAt)) · Updated \(Format.date(record.updatedAt)) · Revision \(record.revision)")
                    .font(.caption).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(record.kind.shortName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if record.isTrashed {
                ToolbarItem { Button("Restore") { Task { await model.restoreFromTrash(record.id) } } }
                ToolbarItem {
                    Button(role: .destructive) { Task { await model.purge(record.id) } } label: {
                        Label("Delete Permanently", systemImage: "trash.slash")
                    }
                }
            } else {
                ToolbarItem { Button("Edit") { Task { await model.beginEdit(record) } } }
                ToolbarItem {
                    Button(role: .destructive) { Task { await model.moveToTrash(record.id) } } label: {
                        Label("Move to Trash", systemImage: "trash")
                    }
                    .help("Move to Trash")
                }
            }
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
        GroupBox {
            VStack(alignment: .leading, spacing: 14) { c() }
                .padding(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Tags that wrap onto new lines instead of overflowing.
struct TagCloud: View {
    let tags: [String]
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) {
                Text($0).font(.callout).padding(.horizontal, 9).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
        }
    }
}

/// Minimal wrapping layout.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// One value with reveal (biometric check, auto-hides after 30 s) and copy.
/// Identifiers and secrets are shown exactly (one line, scrolls sideways — never hyphenated);
/// prose notes wrap. Value and buttons sit side by side when there is room, otherwise stacked.
struct SecretRow: View {
    @EnvironmentObject var model: AppModel
    let label: String
    let value: String
    let concealed: Bool
    let revealKey: String
    var monospaced = false
    var multiline = false

    /// Notes are prose: wrap them. Everything else (usernames, URLs, keys, tokens) is exact text.
    private var isProse: Bool { multiline && !monospaced }

    var body: some View {
        let shown = !concealed || model.isRevealed(revealKey)
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            if multiline {
                valueView(shown)
                buttons(shown)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        valueView(shown).frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                        buttons(shown)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        valueView(shown)
                        buttons(shown)
                    }
                }
            }
        }
    }

    @ViewBuilder private func valueView(_ shown: Bool) -> some View {
        if !shown {
            Text(String(repeating: "•", count: 12)).accessibilityLabel("\(label), hidden")
        } else if isProse {
            Group {
                if concealed { Text(value) } else { Text(value).textSelection(.enabled) }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            // No text selection for concealed values: copying goes through the clipboard policy.
            ExactValueText(text: value, monospaced: monospaced, selectable: !concealed, multiline: multiline)
        }
    }

    private func buttons(_ shown: Bool) -> some View {
        HStack(spacing: 8) {
            if concealed {
                Button(shown ? "Hide" : "Reveal") {
                    if shown { model.hide(revealKey) } else { Task { await model.reveal(revealKey) } }
                }
            }
            Button { Task { await model.copy(value, label: label) } } label: {
                Image(systemName: "doc.on.doc").accessibilityLabel("Copy \(label)")
            }
            .help("Copy \(label)")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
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
            VStack(alignment: .leading, spacing: 10) {
                AdaptiveStack(spacing: 8) {
                    Text("\(codes.filter { !$0.used }.count) of \(codes.count) codes unused").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(shown ? "Hide codes" : "Reveal codes") {
                        if shown { model.hide(key) } else { Task { await model.reveal(key) } }
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                }
                ForEach(codes) { c in
                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { c.used }, set: { _ in
                            Task { await model.toggleRecoveryCode(record.id, codeID: c.id) }
                        })) {
                            Text(shown ? c.value : String(repeating: "•", count: 9))
                                .font(.system(.body, design: .monospaced))
                                .strikethrough(c.used)
                                .foregroundStyle(c.used ? .secondary : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .checkboxStyle()
                        .disabled(record.isTrashed)
                        if shown && !c.used {
                            Button { Task { await model.copy(c.value, label: "Recovery code") } } label: {
                                Image(systemName: "doc.on.doc").accessibilityLabel("Copy code")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                Text("Tick a code once you've used it.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            VStack(alignment: .leading, spacing: 12) {
                if !issuer.isEmpty { Text(issuer).font(.headline) }
                if !account.isEmpty { ExactValueText(text: account, selectable: true).foregroundStyle(.secondary) }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let t = Int64(ctx.date.timeIntervalSince1970)
                    let code = (try? TOTP.code(params, unixTime: t)) ?? "------"
                    let remaining = TOTP.secondsRemaining(period: params.period, unixTime: t)
                    AdaptiveStack(spacing: 12) {
                        HStack(spacing: 12) {
                            Text(shown ? grouped(code) : String(repeating: "•", count: params.digits))
                                .font(.system(size: 30, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            ProgressView(value: Double(remaining), total: Double(params.period))
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                            Text("\(remaining)s").monospacedDigit().foregroundStyle(.secondary)
                        }
                        .fixedSize()
                        Spacer(minLength: 0)
                        HStack(spacing: 8) {
                            Button(shown ? "Hide" : "Show code") {
                                if shown { model.hide(key) } else { Task { await model.reveal(key) } }
                            }
                            if shown {
                                Button { Task { await model.copy(code, label: "Code") } } label: {
                                    Image(systemName: "doc.on.doc").accessibilityLabel("Copy code")
                                }
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .fixedSize()
                    }
                }
                Text("\(params.algorithm.rawValue) · \(params.digits) digits · \(params.period)s. Codes depend on this device's clock.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SecretRow(label: "Setup key (Base32)", value: Base32.encode(params.secret), concealed: true,
                          revealKey: "\(record.id)/totp-seed", monospaced: true)
            }
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func grouped(_ code: String) -> String {
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<mid]) \(code[mid...])"
    }
}
