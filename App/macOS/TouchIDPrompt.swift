import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI

/// The system's Touch ID glyph, bound to the LAContext being evaluated. While it is on screen,
/// macOS shows the Touch ID request here instead of in a separate dialog — which can open on a
/// different Space (for example when Secret Vault is full screen) where nobody sees it.
struct EmbeddedTouchID: NSViewRepresentable {
    let context: LAContext

    func makeNSView(context _: Context) -> LAAuthenticationView {
        LAAuthenticationView(context: context, controlSize: .large)
    }

    func updateNSView(_: LAAuthenticationView, context _: Context) {}
}

/// Dims the window and asks for a fingerprint, with a way to cancel.
struct AuthPromptCard: View {
    let prompt: AuthPrompt
    let biometryName: String

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.25))
                .ignoresSafeArea()
                .contentShape(Rectangle())   // swallow clicks behind the card
                .onTapGesture {}
            VStack(spacing: 14) {
                EmbeddedTouchID(context: prompt.context)
                    .frame(width: 64, height: 64)
                    .accessibilityLabel(biometryName)
                Text("\(biometryName) to \(prompt.reason)")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Place your finger on the \(biometryName) sensor.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Cancel", role: .cancel) { prompt.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(24)
            .frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 20)
            .padding(16)
        }
        .transition(.opacity)
    }
}
