import AppKit
import SecretVaultApple
import SecretVaultCore
import SwiftUI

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
            HStack {
                Group {
                    if show { TextField(prompt, text: $text) } else { SecureField(prompt, text: $text) }
                }
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
                Button(show ? "Hide" : "Show") { show.toggle() }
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
    private let biometry = BiometryStatus.current()
    private let signing = SigningInfo.current()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch step {
            case .welcome: welcome
            case .phrase: phraseStep
            case .verify: verifyStep
            }
        }
        .padding(40)
        .frame(maxWidth: 640, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showRestore) { RestoreSheet().environmentObject(model) }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Secret Vault", systemImage: "lock.shield").font(.largeTitle.weight(.semibold))
            Text("An offline vault for passwords, API keys, recovery codes, SSH keys, notes and 2FA codes. Everything stays on this Mac, encrypted, and only Touch ID opens it.")
                .foregroundStyle(.secondary)
            GroupBox("Security check") {
                VStack(alignment: .leading, spacing: 8) {
                    check(biometry.available && biometry.kind == "Touch ID",
                          biometry.available ? "\(biometry.kind) is set up" : "Touch ID is not available: \(biometry.problem ?? "no biometrics")")
                    check(signing.teamIdentifier != nil,
                          signing.teamIdentifier != nil ? "App is signed by team \(signing.teamIdentifier!)" : "App is not team-signed — Keychain protection will fail (see docs/guides/building.md)")
                    check(true, "No network access (App Sandbox without network entitlement)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }
            Text("You'll get a six-word recovery phrase. It's the only way back in if this Mac is lost or your fingerprints change, so write it down on paper.")
                .font(.callout)
            HStack {
                Button("Restore from a backup…") { showRestore = true }
                Spacer()
                Button("Create a new vault") {
                    phrase = try? RecoveryPhrase.generate()
                    step = .phrase
                }
                .buttonStyle(.borderedProminent)
                .disabled(!biometry.available)
            }
        }
    }

    private var phraseStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your recovery phrase").font(.title.weight(.semibold))
            Text("Write these six words on paper, in order. Keep the paper away from this Mac. Don't photograph it or store it in notes, email or cloud storage.")
                .foregroundStyle(.secondary)
            if let phrase {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                    ForEach(Array(phrase.words.enumerated()), id: \.offset) { i, w in
                        HStack {
                            Text("\(i + 1).").foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                            Text(w).font(.system(.title3, design: .monospaced))
                            Spacer()
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Text("About \(Int(RecoveryPhrase.entropyBits)) bits of randomness. Anyone with this phrase and a backup file can open the backup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("I wrote the six words down on paper", isOn: $wroteItDown)
            HStack {
                Button("Back") { step = .welcome; wroteItDown = false }
                Spacer()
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
                HStack {
                    Text("Word \(pos)").frame(width: 70, alignment: .leading)
                    TextField("", text: Binding(get: { answers[pos] ?? "" }, set: { answers[pos] = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .autocorrectionDisabled()
                        .frame(width: 200)
                }
            }
            HStack {
                Button("Show the phrase again") { step = .phrase; wroteItDown = false }
                Spacer()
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
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(ok ? Color.green : Color.orange)
    }
}

/// Restores a vault from an encrypted backup into a brand-new vault with a new Touch ID-bound key.
struct RestoreSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var fileURL: URL?
    @State private var data: Data?
    @State private var phraseText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Restore from backup").font(.title2.weight(.semibold))
            Text("This creates a new vault on this Mac from your backup file. It needs the backup's recovery phrase. Any existing vault file is kept (renamed), not deleted.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Choose backup file…") {
                    if let url = model.chooseBackupFile(), let d = model.readBackupFile(url) {
                        fileURL = url
                        data = d
                    }
                }
                if let fileURL { Text(fileURL.lastPathComponent).foregroundStyle(.secondary).lineLimit(1) }
            }
            PhraseField(text: $phraseText)
            InlineError()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Restore") {
                    guard let data, let phrase = try? RecoveryPhrase(parsing: phraseText) else { return }
                    Task {
                        if await model.restore(data: data, phrase: phrase) { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(data == nil || (try? RecoveryPhrase(parsing: phraseText)) == nil || model.busy)
            }
            if model.busy { ProgressView("Decrypting backup…").controlSize(.small) }
        }
        .padding(24)
        .frame(width: 520)
        .modifier(SheetTracking())
    }
}

struct RecoveryView: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let message: String
    let isIntegrity: Bool
    @State private var showRestore = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: isIntegrity ? "exclamationmark.octagon" : "person.badge.key")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(isIntegrity ? .red : .orange)
            Text(title).font(.title2.weight(.semibold))
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(isIntegrity
                 ? "The vault file was modified, damaged or replaced. Nothing was repaired automatically. Restore from your most recent backup; the damaged file is kept for inspection."
                 : "This usually happens after fingerprints are added or removed in System Settings → Touch ID. The old key can't be recovered by design. Restore from your encrypted backup with your recovery phrase.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            HStack {
                Button("Show vault folder") { NSWorkspace.shared.activateFileViewerSelecting([model.engine.vaultURL]) }
                Button("Restore from backup…") { showRestore = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showRestore) { RestoreSheet().environmentObject(model) }
    }
}
