import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI

/// The system's Touch ID glyph, bound to the LAContext being evaluated. While it is on screen,
/// macOS shows the Touch ID request here instead of in a separate dialog — which can open on a
/// different Space (for example when Secret Vault is full screen) where nobody sees it.
///
/// The view is given exactly its own natural size (never squeezed into a smaller box, which cut
/// the symbol off, and never stretched), so it always shows whole and takes up only its space.
struct EmbeddedTouchID: NSViewRepresentable {
    let context: LAContext
    var controlSize: NSControl.ControlSize = .regular

    func makeNSView(context _: Context) -> LAAuthenticationView {
        let view = LAAuthenticationView(context: context, controlSize: controlSize)
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateNSView(_: LAAuthenticationView, context _: Context) {}

    func sizeThatFits(_: ProposedViewSize, nsView: LAAuthenticationView, context _: Context) -> CGSize? {
        let natural = nsView.intrinsicContentSize
        if natural.width > 0, natural.height > 0,
           natural.width != NSView.noIntrinsicMetric, natural.height != NSView.noIntrinsicMetric {
            return natural
        }
        let fitting = nsView.fittingSize
        if fitting.width > 0, fitting.height > 0 { return fitting }
        return Self.fallbackSide(controlSize).map { CGSize(width: $0, height: $0) }
    }

    private static func fallbackSide(_ size: NSControl.ControlSize) -> CGFloat? {
        switch size {
        case .mini: return 24
        case .small: return 32
        case .large: return 64
        default: return 48
        }
    }
}

/// Glyph, what it's for, a hint and Cancel. Used inline on the lock screen and inside the card.
struct TouchIDPromptPanel: View {
    let prompt: AuthPrompt
    let biometryName: String
    var body: some View {
        VStack(spacing: 12) {
            EmbeddedTouchID(context: prompt.context)
                .fixedSize()
                .padding(4)
                .accessibilityLabel(biometryName)
            VStack(spacing: 4) {
                Text("\(biometryName) to \(prompt.reason)")
                    .font(.headline)
                Text("Place your finger on the \(biometryName) key.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Button("Cancel", role: .cancel) { prompt.cancel() }
                .keyboardShortcut(.cancelAction)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shown over an unlocked window (reveal, copy, export, settings…): a small card, centred,
/// never wider than the window, scrolling if the window is shorter than the card.
struct AuthPromptCard: View {
    let prompt: AuthPrompt
    let biometryName: String

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.2))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}   // keep clicks off the content behind
            CenteredScroll(maxWidth: 320) {
                TouchIDPromptPanel(prompt: prompt, biometryName: biometryName)
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            }
        }
        .transition(.opacity)
    }
}
