import SecretVaultApple
import SecretVaultCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Six-word recovery phrase input. Accepts any spacing and case; flags words not in the list.
struct PhraseField: View {
    @Binding var text: String
    var prompt = "Recovery phrase (6 words)"
    @State private var show = false

    var words: [String] { text.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init) }
    var unknown: [String] { words.filter { !Wordlist.contains($0) } }
    var phrase: RecoveryPhrase? { try? RecoveryPhrase(parsing: text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Group {
                    // The prompt is a placeholder, not a label: in a Mac form a label would take
                    // half the row and squeeze the field.
                    if show { TextField(prompt, text: $text, prompt: Text(prompt)) }
                    else { SecureField(prompt, text: $text, prompt: Text(prompt)) }
                }
                .labelsHidden()
                .font(.system(.body, design: .monospaced))
                .secretTextInput()
                .frame(maxWidth: .infinity)
                Button(show ? "Hide" : "Show") { show.toggle() }
                    .fixedSize()
            }
            Group {
                if !unknown.isEmpty {
                    Text("Not in the word list: \(unknown.joined(separator: ", "))").foregroundStyle(.red)
                } else if !words.isEmpty && words.count != 6 {
                    Text("\(words.count) of 6 words").foregroundStyle(.secondary)
                } else if phrase != nil {
                    Label("Valid phrase format", systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    enum Step { case welcome, phrase, verify }
    @State private var step: Step = .welcome
    @State private var phrase: RecoveryPhrase?
    @State private var wroteItDown = false
    @State private var positions: [Int] = []
    @State private var answers: [Int: String] = [:]
    @State private var showRestore = false
    @State private var showAbout = false
    @State private var didApplyDemo = false
    @ScaledMetric(relativeTo: .title3) private var wordCellMin: CGFloat = 150
    private let signing = SigningInfo.current()

    var body: some View {
        CenteredScroll(maxWidth: 640) {
            VStack(alignment: .leading, spacing: 20) {
                switch step {
                case .welcome: welcome
                case .phrase: phraseStep
                case .verify: verifyStep
                }
            }
        }
        .sheet(isPresented: $showRestore) { RestoreSheet().environmentObject(model) }
        .sheet(isPresented: $showAbout) { AboutLegalView(standalone: true).environmentObject(model) }
        .onAppear(perform: applyDemo)
    }

    private func applyDemo() {
        #if DEBUG
        guard !didApplyDemo, let demo = model.demo else { return }
        didApplyDemo = true
        step = demo.onboardingStep
        if step != .welcome {
            phrase = DemoData.phrase
            wroteItDown = step == .verify
            positions = [2, 4, 6]
        }
        #endif
    }

    private var canCreate: Bool {
        #if DEBUG
        if model.demo != nil { return true }
        #endif
        return model.biometry.available
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Secret Vault", systemImage: "lock.shield")
                .font(.largeTitle.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text("An offline vault for passwords, API keys, recovery codes, SSH keys, notes and 2FA codes. Everything stays on this \(Platform.deviceNoun), encrypted, and only \(model.biometryName) opens it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GroupBox("Security check") {
                VStack(alignment: .leading, spacing: 10) {
                    check(model.biometry.available,
                          model.biometry.available ? "\(model.biometry.kind) is set up"
                                                   : "\(model.biometryName) is not available: \(model.biometry.problem ?? "not set up")")
                    #if os(macOS)
                    check(signing.teamIdentifier != nil,
                          signing.teamIdentifier.map { "App is signed by team \($0)" } ?? "App is not team-signed — Keychain protection will fail")
                    #endif
                    check(true, "No network access")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            Text("You'll get a six-word recovery phrase. It's the only way back in if this \(Platform.deviceNoun) is lost or its \(model.biometryName) data changes, so write it down on paper.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            ActionRow {
                Button("Restore from a backup…") { showRestore = true }
            } primary: {
                Button("Create a new vault") {
                    phrase = try? RecoveryPhrase.generate()
                    step = .phrase
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canCreate)
            }
            Button("Privacy, licence and credits") { showAbout = true }
                .buttonStyle(.borderless)
                .font(.callout)
        }
    }

    private var phraseStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your recovery phrase").font(.title.weight(.semibold))
            Text("Write these six words on paper, in order. Keep the paper away from this \(Platform.deviceNoun). Don't photograph it or store it in notes, email or cloud storage.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let phrase {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: wordCellMin), spacing: 10)], spacing: 10) {
                    ForEach(Array(phrase.words.enumerated()), id: \.offset) { i, w in
                        HStack(spacing: 8) {
                            Text("\(i + 1).").foregroundStyle(.secondary).monospacedDigit()
                            Text(w).font(.system(.title3, design: .monospaced))
                                .lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Text("About \(Int(RecoveryPhrase.entropyBits)) bits of randomness. Anyone with this phrase and a backup file can open the backup.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("I wrote the six words down on paper", isOn: $wroteItDown)
            ActionRow {
                Button("Back") { step = .welcome; wroteItDown = false }
            } primary: {
                Button("Continue") {
                    positions = (try? RecoveryPhrase.verificationPositions()) ?? [1, 3, 6]
                    answers = [:]
                    step = .verify
                }
                .buttonStyle(.borderedProminent)
                .disabled(!wroteItDown)
            }
        }
    }

    private var verifyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Confirm your phrase").font(.title.weight(.semibold))
            Text("Type the requested words from your paper copy.").foregroundStyle(.secondary)
            ForEach(positions, id: \.self) { pos in
                AdaptiveStack(spacing: 8) {
                    Text("Word \(pos)").frame(minWidth: 70, alignment: .leading)
                    TextField("word \(pos)", text: Binding(get: { answers[pos] ?? "" }, set: { answers[pos] = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .secretTextInput()
                        .frame(minWidth: 160, maxWidth: 280)
                }
            }
            ActionRow {
                Button("Show the phrase again") { step = .phrase; wroteItDown = false }
            } primary: {
                Button("Create vault") {
                    guard let phrase else { return }
                    Task {
                        if await model.createVault(phrase: phrase) { self.phrase = nil }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!answersCorrect || model.busy)
            }
        }
    }

    private var answersCorrect: Bool {
        guard let phrase else { return false }
        return positions.allSatisfy {
            (answers[$0] ?? "").trimmingCharacters(in: .whitespaces).lowercased() == phrase.words[$0 - 1]
        }
    }

    private func check(_ ok: Bool, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }
        .foregroundStyle(ok ? Color.green : Color.orange)
    }
}

/// Lets a sheet pick a backup file with the system picker (both platforms).
struct BackupFilePicker: View {
    @EnvironmentObject var model: AppModel
    @Binding var data: Data?
    @Binding var fileName: String?
    @State private var showImporter = false

    var body: some View {
        LabeledContent("Backup file") {
            Button(fileName ?? "Choose…") { showImporter = true; model.panelOpen = true }
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.svBackup, .data]) { result in
            model.panelOpen = false
            if case .success(let url) = result, let d = model.loadBackup(from: url) {
                data = d
                fileName = url.lastPathComponent
            }
        }
    }
}

/// Restores a vault from an encrypted backup into a brand-new vault with a new biometry-bound key.
struct RestoreSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var fileName: String?
    @State private var data: Data?
    @State private var phraseText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This creates a new vault on this \(Platform.deviceNoun) from your backup file. It needs the backup's recovery phrase. Any existing vault file is kept (renamed), not deleted.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    BackupFilePicker(data: $data, fileName: $fileName)
                    PhraseField(text: $phraseText)
                }
                if model.errorMessage != nil { Section { InlineError() } }
                if model.busy { Section { ProgressView("Decrypting backup…") } }
            }
            .formStyle(.grouped)
            .navigationTitle("Restore from backup")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore") {
                        guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task { if await model.restore(data: data, phrase: phrase) { dismiss() } }
                    }
                    .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
        }
        .sheetSize(width: 540, height: 460)
        .modifier(SheetTracking())
    }
}

struct RecoveryView: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let message: String
    let isIntegrity: Bool
    @State private var showRestore = false

    private var canRelink: Bool {
        if !isIntegrity, case .available = model.rebindStatus { return true }
        return false
    }

    var body: some View {
        CenteredScroll(maxWidth: 560) {
            if canRelink {
                RelinkPanel(showRestore: $showRestore)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: isIntegrity ? "exclamationmark.octagon" : "person.badge.key")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(isIntegrity ? .red : .orange)
                    Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                    Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(isIntegrity
                         ? "The vault file was modified, damaged or replaced. Nothing was repaired automatically. Restore from your most recent backup; the damaged file is kept for inspection."
                         : "This usually happens after fingerprints or Face ID are changed in Settings. The old key can't be recovered by design. Restore from your encrypted backup with your recovery phrase.")
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    AdaptiveStack(spacing: 12, horizontalAlignment: .center) {
                        #if os(macOS)
                        Button("Show vault folder") { NSWorkspace.shared.activateFileViewerSelecting([model.engine.vaultURL]) }
                        #endif
                        Button("Restore from backup…") { showRestore = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .sheet(isPresented: $showRestore) { RestoreSheet().environmentObject(model) }
    }
}

/// After a fingerprint / Face ID change (ADR-021): warn first, then let the owner confirm with
/// the recovery phrase. The warning comes before the phrase field on purpose.
struct RelinkPanel: View {
    @EnvironmentObject var model: AppModel
    @Binding var showRestore: Bool
    @State private var phraseText = ""

    private var changed: Bool? {
        if case .available(let c) = model.rebindStatus { return c }
        return nil
    }

    private var headline: String {
        changed == false
            ? "Secret Vault's key is no longer usable on this \(Platform.deviceNoun)"
            : "\(model.biometryName) on this \(Platform.deviceNoun) has changed"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "person.badge.key").foregroundStyle(.orange).font(.title2)
                Text(headline).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            if let at = model.keyLostNoticedAt {
                Text("Noticed \(Format.date(at)). The vault is locked and nothing in it has changed.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            // 1. The warning.
            VStack(alignment: .leading, spacing: 8) {
                Label("Didn't change it yourself?", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(.orange)
                Text("Someone may know your \(Platform.deviceNoun) password. **Don't enter your recovery phrase on this \(Platform.deviceNoun).** Change your password, check \(model.biometryName) in Settings, and restore your backup on a device you trust.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.4)))

            // 2. The owner's path.
            VStack(alignment: .leading, spacing: 8) {
                Text("If it was you").font(.headline)
                Text("Enter your 6-word recovery phrase to confirm. Nothing is lost: the vault gets a new key linked to your current \(model.biometryName), and the change is saved in its history.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                PhraseField(text: $phraseText)
                if model.errorMessage != nil { InlineError() }
                if model.busy {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking your phrase…") }
                        .foregroundStyle(.secondary)
                }
                ActionRow {
                    Button("Restore from backup instead…") { showRestore = true }
                } primary: {
                    Button("Confirm It's Me") {
                        guard let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task {
                            if await model.relink(phrase: phrase) { phraseText = "" }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled((try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
        }
    }
}

/// Turns on fingerprint-change protection for a vault created before it existed.
struct EnableRelinkSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var phraseText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("If \(model.biometryName) on this \(Platform.deviceNoun) ever changes, Secret Vault will ask for your recovery phrase to confirm it's you, instead of needing a backup file. Nothing is lost either way.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("To turn this on, enter this vault's recovery phrase once. Secret Vault also switches to a new vault key.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section { PhraseField(text: $phraseText) }
                if model.errorMessage != nil { Section { InlineError() } }
                if model.busy { Section { ProgressView("Setting up…") } }
            }
            .formStyle(.grouped)
            .navigationTitle("Fingerprint Changes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.errorMessage = nil; dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Turn On") {
                        guard let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                        Task { if await model.enableRelink(phrase: phrase) { dismiss() } }
                    }
                    .disabled((try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
                }
            }
        }
        .sheetSize(width: 540, height: 440)
    }
}
