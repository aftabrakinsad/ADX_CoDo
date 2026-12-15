import SecretVaultCore
import SwiftUI

/// Shows the current error inside a sheet (alerts on the main window can't appear over sheets).
struct InlineError: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let e = model.errorMessage {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(e).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { model.errorMessage = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }
                    .buttonStyle(.borderless)
            }
            .font(.callout)
        }
    }
}

/// Marks a sheet as open so errors render inline in it.
struct SheetTracking: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View {
        content
            .onAppear { model.sheetOpen = true; model.errorMessage = nil }
            .onDisappear { model.sheetOpen = false; model.errorMessage = nil }
    }
}

struct RecordEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let original: VaultRecord
    let isNew: Bool

    @State private var title = ""
    @State private var notes = ""
    @State private var tagsText = ""
    @State private var custom: [CustomField] = []
    // Type-specific
    @State private var a = ""          // username / provider / issuer
    @State private var b = ""          // password / key / ssh key / note content / base32 secret
    @State private var c = ""          // website / environment / public key / account
    @State private var showSecret = false
    @State private var codes: [RecoveryCode] = []
    @State private var newCodes = ""
    @State private var algorithm: TOTPAlgorithm = .sha1
    @State private var digits = 6
    @State private var period = 30
    @State private var otpauth = ""

    init(original: VaultRecord, isNew: Bool) {
        self.original = original
        self.isNew = isNew
        _title = State(initialValue: original.title)
        _notes = State(initialValue: original.notes)
        _tagsText = State(initialValue: original.tags.joined(separator: ", "))
        _custom = State(initialValue: original.customFields)
        switch original.payload {
        case let .password(u, p, w): _a = State(initialValue: u); _b = State(initialValue: p); _c = State(initialValue: w)
        case let .apiKey(p, k, e): _a = State(initialValue: p); _b = State(initialValue: k); _c = State(initialValue: e)
        case let .recoveryCodes(list): _codes = State(initialValue: list)
        case let .sshPrivateKey(k, pub): _b = State(initialValue: k); _c = State(initialValue: pub)
        case let .secureNote(content): _b = State(initialValue: content)
        case let .totp(p, issuer, account):
            _a = State(initialValue: issuer)
            _b = State(initialValue: p.secret.isEmpty ? "" : Base32.encode(p.secret))
            _c = State(initialValue: account)
            _algorithm = State(initialValue: p.algorithm)
            _digits = State(initialValue: p.digits)
            _period = State(initialValue: p.period)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                }
                Section(original.kind.displayName) { kindFields }
                Section {
                    ForEach($custom) { $f in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField("Field name", text: $f.label)
                                Button(role: .destructive) { custom.removeAll { $0.id == f.id } } label: {
                                    Image(systemName: "minus.circle").accessibilityLabel("Remove field")
                                }
                                .buttonStyle(.borderless)
                            }
                            Group {
                                if f.concealed { SecureField("Value", text: $f.value) } else { TextField("Value", text: $f.value) }
                            }
                            .secretTextInput()
                            Toggle("Hide this value", isOn: $f.concealed)
                        }
                        .padding(.vertical, 2)
                    }
                    Button("Add field") {
                        if let id = try? RecordID.random() { custom.append(CustomField(id: id, label: "", value: "", concealed: true)) }
                    }
                } header: {
                    Text("Custom fields")
                }
                Section("Organise") {
                    TextField("Tags (comma separated)", text: $tagsText).secretTextInput()
                    editor("Notes", $notes, monospaced: false, minHeight: 70)
                }
                Section {
                    Text("Values are saved exactly as entered — nothing is trimmed or reformatted.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.errorMessage != nil { InlineError() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New \(original.kind.shortName)" : "Edit \(original.kind.shortName)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.errorMessage = nil; Task { await model.endEdit() }; dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(model.busy) }
            }
        }
        .sheetSize(width: 620, height: 680)
        .modifier(SecureInputScope())
    }

    @ViewBuilder private var kindFields: some View {
        switch original.kind {
        case .password:
            TextField("Username or email", text: $a).secretTextInput()
            secretField("Password", $b)
            TextField("Website", text: $c).secretTextInput()
        case .apiKey:
            TextField("Provider (e.g. GitHub, AWS)", text: $a)
            secretField("Key or token", $b)
            TextField("Environment (e.g. production)", text: $c)
        case .recoveryCodes:
            ForEach($codes) { $code in
                HStack(spacing: 10) {
                    Toggle(isOn: $code.used) {
                        Text(code.value).font(.system(.body, design: .monospaced)).strikethrough(code.used)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .checkboxStyle()
                    Button(role: .destructive) { codes.removeAll { $0.id == code.id } } label: {
                        Image(systemName: "minus.circle").accessibilityLabel("Remove code")
                    }
                    .buttonStyle(.borderless)
                }
            }
            editor("Add codes — one per line (paste the whole list)", $newCodes, monospaced: true, minHeight: 100)
            Text("\(parsedNewCodes.count) new code\(parsedNewCodes.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
        case .sshPrivateKey:
            editor("Private key (PEM / OpenSSH)", $b, monospaced: true, minHeight: 160)
            editor("Public key (optional)", $c, monospaced: true, minHeight: 60)
        case .secureNote:
            editor("Note", $b, monospaced: false, minHeight: 220)
        case .totp:
            AdaptiveStack(spacing: 8) {
                TextField("Paste an otpauth://totp/… link (optional)", text: $otpauth).secretTextInput()
                Button("Use link") { applyURI() }.disabled(otpauth.isEmpty).fixedSize()
            }
            secretField("Setup key (Base32)", $b)
            TextField("Issuer (e.g. GitHub)", text: $a)
            TextField("Account", text: $c).secretTextInput()
            Picker("Algorithm", selection: $algorithm) { ForEach(TOTPAlgorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            Picker("Digits", selection: $digits) { ForEach([6, 7, 8], id: \.self) { Text("\($0)").tag($0) } }
            Stepper("Period: \(period) seconds", value: $period, in: TOTPParameters.allowedPeriods, step: 5)
            if let p = totpParams, let code = try? TOTP.code(p, unixTime: Int64(Date().timeIntervalSince1970)) {
                Text("Current code: \(code). Compare it with the site before relying on it.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func secretField(_ label: String, _ binding: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Group {
                if showSecret { TextField(label, text: binding) } else { SecureField(label, text: binding) }
            }
            .secretTextInput()
            Button { showSecret.toggle() } label: {
                Image(systemName: showSecret ? "eye.slash" : "eye").accessibilityLabel(showSecret ? "Hide" : "Show")
            }
            .buttonStyle(.borderless)
        }
    }

    private func editor(_ label: String, _ binding: Binding<String>, monospaced: Bool, minHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: binding)
                .font(monospaced ? .system(.body, design: .monospaced) : .body)
                .frame(minHeight: minHeight)
                .secretTextInput()
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    /// Lines kept exactly as typed (no trimming); empty lines skipped.
    private var parsedNewCodes: [String] {
        newCodes.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var totpParams: TOTPParameters? {
        guard let secret = try? Base32.decode(b) else { return nil }
        let p = TOTPParameters(secret: secret, algorithm: algorithm, digits: digits, period: period)
        return (try? p.validate()) != nil ? p : nil
    }

    private func applyURI() {
        do {
            let r = try TOTP.parseURI(otpauth)
            b = Base32.encode(r.params.secret)
            algorithm = r.params.algorithm
            digits = r.params.digits
            period = r.params.period
            if let i = r.issuer { a = i }
            if let acc = r.account { c = acc }
            otpauth = ""
            if title.isEmpty { title = r.issuer ?? r.account ?? "" }
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func save() {
        var r = original
        r.title = title
        r.notes = notes
        r.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        r.customFields = custom
        do {
            switch original.kind {
            case .password: r.payload = .password(username: a, password: b, website: c)
            case .apiKey: r.payload = .apiKey(provider: a, key: b, environment: c)
            case .recoveryCodes:
                var all = codes
                for line in parsedNewCodes { all.append(RecoveryCode(id: try RecordID.random(), value: line)) }
                r.payload = .recoveryCodes(codes: all)
            case .sshPrivateKey: r.payload = .sshPrivateKey(keyText: b, publicKey: c)
            case .secureNote: r.payload = .secureNote(content: b)
            case .totp:
                let secret = try Base32.decode(b)
                r.payload = .totp(TOTPParameters(secret: secret, algorithm: algorithm, digits: digits, period: period),
                                  issuer: a, account: c)
            }
            try RecordValidator.validate(r)
        } catch {
            model.errorMessage = error.localizedDescription
            return
        }
        Task {
            if await model.save(r) {
                model.errorMessage = nil
                dismiss()
            }
        }
    }
}
