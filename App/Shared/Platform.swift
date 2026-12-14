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
    static let didBecomeActive = NSApplication.didBecomeActiveNotification
    static let willResignActive = NSApplication.willResignActiveNotification
    #else
    static let didBecomeActive = UIApplication.didBecomeActiveNotification
    static let willResignActive = UIApplication.willResignActiveNotification
    #endif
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
    /// On the Mac the sheet is never larger than the window it's attached to (a sheet wider than
    /// its window hangs off both sides), so long lines wrap instead of widening the sheet.
    func sheetSize(width: CGFloat, height: CGFloat) -> some View {
        modifier(SheetSizing(width: width, height: height))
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

/// A secondary + primary button pair. Side by side (secondary left, primary right) when they fit;
/// otherwise stacked with the primary action first and both full-width — never a gap, never overlap.
struct ActionRow<Secondary: View, Primary: View>: View {
    @ViewBuilder var secondary: () -> Secondary
    @ViewBuilder var primary: () -> Primary

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                secondary().fixedSize()
                Spacer(minLength: 12)
                primary().fixedSize()
            }
            VStack(spacing: 10) {
                primary().frame(maxWidth: .infinity)
                secondary().frame(maxWidth: .infinity)
            }
        }
    }
}

/// Shows an identifier or secret exactly as stored on one line and scrolls sideways when it is
/// longer than the space. (Wrapping lets the system insert hyphens into emails, URLs and keys,
/// which would display a value that differs from the real one.)
struct ExactValueText: View {
    let text: String
    var monospaced = false
    var selectable = false
    var multiline = false   // keep the value's own line breaks (e.g. SSH keys), never wrap

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Group {
                if selectable { Text(text).textSelection(.enabled) } else { Text(text) }
            }
            .font(monospaced ? .system(.body, design: .monospaced) : .body)
            .lineLimit(multiline ? nil : 1)
            .fixedSize()
            .padding(.vertical, 1)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// Hosts the in-window Touch ID card (macOS). The root window shows it unless a sheet is up;
/// a sheet shows it itself, so the card is never hidden behind the sheet.
struct AuthPromptHost: ViewModifier {
    @EnvironmentObject var model: AppModel
    let inSheet: Bool

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .overlay {
                // The lock screen shows the prompt inline instead (see LockedView).
                if let prompt = model.authPrompt, model.sheetOpen == inSheet, inSheet || model.isUnlocked {
                    AuthPromptCard(prompt: prompt, biometryName: model.biometryName)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: model.authPrompt?.id)
        #else
        content
        #endif
    }
}

extension View {
    func authPromptHost(inSheet: Bool) -> some View { modifier(AuthPromptHost(inSheet: inSheet)) }
}

private struct HostWindowSizeKey: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
    /// Content size of the window a sheet belongs to (set by RootView).
    var hostWindowSize: CGSize? {
        get { self[HostWindowSizeKey.self] }
        set { self[HostWindowSizeKey.self] = newValue }
    }
}

struct SheetSizing: ViewModifier {
    let width: CGFloat
    let height: CGFloat
    @Environment(\.hostWindowSize) private var host

    func body(content: Content) -> some View {
        #if os(macOS)
        let maxW = max(300, (host?.width ?? 10_000) - 16)
        let maxH = max(280, (host?.height ?? 10_000) - 24)
        content.frame(minWidth: min(width, 320, maxW), idealWidth: min(width, maxW), maxWidth: maxW,
                      minHeight: min(height, 300, maxH), idealHeight: min(height, maxH), maxHeight: maxH)
        #else
        content
        #endif
    }
}
