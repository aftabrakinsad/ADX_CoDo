import SwiftUI

/// Settings → About & Legal (F30). Everything here is static text bundled
/// with the app: it opens without unlocking anything and never touches the
/// vault. The links open in the system browser; the app itself still has no
/// network access.
struct AboutLegalView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    /// True when shown on its own (a sheet or the demo), false when pushed
    /// from Settings, which already has its own toolbar.
    var standalone = false

    var body: some View {
        if standalone {
            NavigationStack { content.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
                .sheetSize(width: 640, height: 720)
        } else {
            content
        }
    }

    private var content: some View {
        ScrollViewReader { proxy in
            form
                .onAppear {
                    #if DEBUG
                    // Demo screen "about-end": open scrolled to the last sections, for layout review.
                    if model.demo?.screen == "about-end" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo("source", anchor: .bottom) }
                    }
                    #endif
                }
        }
    }

    private var form: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label {
                        Text(AppInfo.name).font(.title2.weight(.semibold))
                    } icon: {
                        Image(systemName: "lock.shield.fill").foregroundStyle(.tint)
                    }
                    Text("Version \(AppInfo.version)").foregroundStyle(.secondary)
                    Text("An offline vault for passwords, API keys, recovery codes, SSH keys, notes and 2FA codes.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }

            Section {
                AboutPoint("No account, no tracking, no ads",
                           "Secret Vault has no sign-up, no analytics and no crash reporting. The developer receives nothing.")
                AboutPoint("No internet access",
                           "The app has no permission to use the network, so it can't send anything anywhere. There is nothing to sync.")
                AboutPoint("Everything stays on this \(Platform.deviceNoun), encrypted",
                           "Your vault is one encrypted file. Its key is kept in the Keychain and only \(model.biometryName) can release it.")
                AboutPoint("Your fingerprint or face never reaches the app",
                           "The system checks it and only tells Secret Vault whether the check succeeded.")
                AboutPoint("Backups go only where you save them",
                           "Exported backups are encrypted with your recovery phrase. Where you keep them, and who can see them, is up to you.")
                Link(destination: AppInfo.privacyURL) { Label("Full privacy policy", systemImage: "hand.raised") }
            } header: {
                Text("Privacy")
            }

            Section {
                Text("Secret Vault is free, open-source software provided \u{201C}as is\u{201D}, without warranty of any kind.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("You are responsible for your recovery phrase and your backups. If you lose access to this \(Platform.deviceNoun) and also lose the phrase or the backups, nobody (including the developer) can recover your data. That is how the encryption is designed to work.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("No warranty")
            }

            Section {
                LabeledContent("Licence", value: "MIT")
                LabeledContent("Copyright", value: AppInfo.copyright)
                DisclosureGroup("Full licence text") {
                    Text(LegalText.mit)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                }
            } header: {
                Text("Licence")
            }

            Section {
                ForEach(LegalText.credits) { credit in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(credit.name).font(.body.weight(.medium))
                        Text(credit.detail)
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Link(credit.licence, destination: credit.licenceURL).font(.caption)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Third-party software")
            }

            Section {
                Link(destination: AppInfo.repositoryURL) { Label("Source code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                Link(destination: AppInfo.securityURL) { Label("Report a security problem", systemImage: "exclamationmark.shield") }
                Text("Links open in your browser. Secret Vault itself never connects to the internet.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Source and security")
            }
            .id("source")
        }
        .formStyle(.grouped)
        .navigationTitle("About & Legal")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// One privacy statement: a short bold claim and a sentence explaining it.
private struct AboutPoint: View {
    let title: String
    let detail: String
    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

enum AppInfo {
    static let name = "Secret Vault"
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
    static let copyright = "© 2026 Rakin S. Aftab"
    static let repositoryURL = URL(string: "https://github.com/aftabrakinsad/secret_vault")!
    static let privacyURL = URL(string: "https://github.com/aftabrakinsad/secret_vault/blob/master/PRIVACY.md")!
    static let securityURL = URL(string: "https://github.com/aftabrakinsad/secret_vault/blob/master/SECURITY.md")!
}

enum LegalText {
    struct Credit: Identifiable {
        let name: String
        let detail: String
        let licence: String
        let licenceURL: URL
        var id: String { name }
    }

    static let credits: [Credit] = [
        Credit(name: "Argon2 reference implementation",
               detail: "© 2015 Daniel Dinu, Dmitry Khovratovich, Jean-Philippe Aumasson and Samuel Neves. Used to turn your recovery phrase into a key. Offered under CC0 1.0 or Apache 2.0; used here under CC0 1.0.",
               licence: "CC0 1.0 Universal",
               licenceURL: URL(string: "https://creativecommons.org/publicdomain/zero/1.0/")!),
        Credit(name: "EFF Large Wordlist for Passphrases",
               detail: "© Electronic Frontier Foundation. The 7,776 words your recovery phrase is drawn from. Used unchanged.",
               licence: "CC BY 3.0 US",
               licenceURL: URL(string: "https://creativecommons.org/licenses/by/3.0/us/")!),
    ]

    static let mit = """
    MIT License

    Copyright (c) 2026 Rakin S. Aftab

    Permission is hereby granted, free of charge, to any person obtaining a copy \
    of this software and associated documentation files (the "Software"), to deal \
    in the Software without restriction, including without limitation the rights \
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
    copies of the Software, and to permit persons to whom the Software is \
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all \
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
    SOFTWARE.
    """
}
