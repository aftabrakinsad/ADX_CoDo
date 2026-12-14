import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI

/// The system's Touch ID glyph, bound to the LAContext being evaluated. While it is on screen,
/// macOS shows the Touch ID request here instead of in a separate dialog — which can open on a
/// different Space (for example when Secret Vault is full screen) where nobody sees it.
///
/// `LAAuthenticationView` has its own idea of how big it is, so it sits inside a clipping box
/// that is exactly the size SwiftUI gives it: it can never draw outside its slot.
struct EmbeddedTouchID: NSViewRepresentable {
    let context: LAContext

    final class Box: NSView {
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override var isFlipped: Bool { true }
    }

    func makeNSView(context _: Context) -> Box {
        let box = Box()
        box.wantsLayer = true
        box.layer?.masksToBounds = true
        let glyph = LAAuthenticationView(context: context, controlSize: .regular)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        box.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            glyph.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            glyph.topAnchor.constraint(equalTo: box.topAnchor),
            glyph.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        return box
    }

    func updateNSView(_: Box, context _: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: Box, context _: Context) -> CGSize? {
        // Square, and only as large as offered.
        let side = min(proposal.width ?? 44, proposal.height ?? 44)
        return CGSize(width: side, height: side)
    }
}

/// Glyph, what it's for, a hint and Cancel. Used inline on the lock screen and inside the card.
struct TouchIDPromptPanel: View {
    let prompt: AuthPrompt
    let biometryName: String
    @ScaledMetric(relativeTo: .title) private var glyphSide: CGFloat = 44

    var body: some View {
        VStack(spacing: 12) {
            EmbeddedTouchID(context: prompt.context)
                .frame(width: min(glyphSide, 64), height: min(glyphSide, 64))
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
