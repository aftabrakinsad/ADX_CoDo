import SecretVaultCore
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
import Carbon
#else
import UIKit
#endif

extension UTType {
    /// Secret Vault encrypted backup (.svbackup). Declared in both Info.plists.
    static let svBackup = UTType(exportedAs: "com.rakinsadaftab.secretvault.backup", conformingTo: .data)
}

enum Platform {
    #if os(macOS)
    static let isMac = true
    static let deviceNoun = "Mac"
    #else
    static let isMac = false
    static var deviceNoun: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    #endif
}

/// The encrypted bytes handed to `.fileExporter`. Already sealed; nothing secret is in plaintext.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.svBackup] }
    static var writableContentTypes: [UTType] { [.svBackup] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let d = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = d
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Runs `body` with access to a user-picked file (required on iOS; harmless on macOS).
func withSecurityScope<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
    let started = url.startAccessingSecurityScopedResource()
    defer { if started { url.stopAccessingSecurityScopedResource() } }
    return try body()
}

/// Lays children out in a row when they fit, otherwise in a column. Prevents overlap on narrow widths.
struct AdaptiveStack<Content: View>: View {
    var spacing: CGFloat = 10
    var horizontalAlignment: HorizontalAlignment = .leading
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: spacing) { content() }
            VStack(alignment: horizontalAlignment, spacing: spacing) { content() }
        }
    }
}

extension View {
    /// Sheet sizing: macOS sheets need an explicit, resizable size; iOS sheets size themselves.
    @ViewBuilder
    func sheetSize(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
        self.frame(minWidth: min(width, 460), idealWidth: width, maxWidth: .infinity,
                   minHeight: min(height, 380), idealHeight: height, maxHeight: .infinity)
        #else
        self
        #endif
    }

    /// Content column that never grows wider than is comfortable to read, centred on wide screens.
    func readableWidth(_ max: CGFloat = 640) -> some View {
        self.frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}

/// macOS: stops other processes observing keystrokes while a secret editor is open (Secure Event Input).
/// iOS has no equivalent API; secure text fields already protect single-line secrets.
struct SecureInputScope: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .onAppear { EnableSecureEventInput() }
            .onDisappear { DisableSecureEventInput() }
        #else
        content
        #endif
    }
}

extension View {
    /// For secrets and recovery words: no autocorrect, no auto-capitalisation.
    @ViewBuilder
    func secretTextInput() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }

    /// Checkbox on macOS; standard switch on iOS.
    @ViewBuilder
    func checkboxStyle() -> some View {
        #if os(macOS)
        self.toggleStyle(.checkbox)
        #else
        self
        #endif
    }
}

/// Centres short content vertically and scrolls when it doesn't fit (small windows, large text).
struct CenteredScroll<Content: View>: View {
    var maxWidth: CGFloat = 560
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content()
                    .padding(.horizontal, geo.size.width < 420 ? 20 : 32)
                    .padding(.vertical, 28)
                    .readableWidth(maxWidth)
                    .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
