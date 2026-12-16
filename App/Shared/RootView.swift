import SecretVaultApple
import SecretVaultCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    /// The window's content size, handed to sheets so they never come out larger than the window.
    @State private var windowSize: CGSize?

    var body: some View {
        Group {
            switch model.state {
            case .noVault:
                OnboardingView()
            case .locked, .authenticating:
                LockedView()
            case .unlocked:
                MainView(initialCompactColumn: model.initialCompactColumn)
            case .recoveryRequired(let message):
                RecoveryView(title: "Recovery required", message: message, isIntegrity: false)
            case .integrityError(let message):
                RecoveryView(title: "The vault failed its integrity check", message: message, isIntegrity: true)
            }
        }
        // iOS/iPadOS: hide content while inactive so the app-switcher snapshot shows nothing.
        .overlay {
            #if os(iOS)
            if scenePhase != .active && model.state == .unlocked { PrivacyCover() }
            #endif
        }
        .authPromptHost(inSheet: false)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { windowSize = g.size }
                .onChange(of: g.size) { _, size in windowSize = size }
        })
        .environment(\.hostWindowSize, windowSize)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        .alert("Secret Vault", isPresented: Binding(get: { model.errorMessage != nil && !model.sheetOpen },
                                                   set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            // Background = app switched away, screen locked or device asleep. (Inactive also happens
            // during the biometric prompt itself, so it only hides content — see PrivacyCover.)
            if phase == .background, model.state == .unlocked, !model.isInteractingWithSystemUI {
                model.lock(.backgrounded)
            }
        }
        #if os(iOS)
        .simultaneousGesture(TapGesture().onEnded { model.noteActivity() })
        #endif
    }
}

#if os(iOS)
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            Image(systemName: "lock.shield").font(.system(size: 56, weight: .light)).foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
    }
}
#endif

struct LockedView: View {
    @EnvironmentObject var model: AppModel

    private var unlockButton: some View {
        Button {
            Task { await model.unlock() }
        } label: {
            Label {
                Text("Unlock with \(model.biometryName)")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: model.biometry.kind == "Face ID" ? "faceid" : "touchid")
            }
            .frame(maxWidth: 320)
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(model.busy)
    }

    private var waitingRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Waiting for \(model.biometryName)…")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    var body: some View {
        CenteredScroll(maxWidth: 480) {
            VStack(spacing: 18) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Secret Vault is locked")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("Unlocking needs \(model.biometryName). Your device passcode or password can't unlock the vault.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                #if os(macOS)
                if let prompt = model.authPrompt, !model.sheetOpen {
                    // Touch ID is waiting: show it right here, in place of the button.
                    TouchIDPromptPanel(prompt: prompt, biometryName: model.biometryName)
                        .padding(.top, 4)
                } else {
                    unlockButton
                    if model.busy { waitingRow }
                }
                #else
                unlockButton
                if model.busy { waitingRow }
                #endif
                #if DEBUG
                if model.demo != nil, model.authPrompt == nil {
                    Text("Demo copy with test data. \(model.biometryName) is simulated here, so no prompt appears.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                #endif
            }
        }
        .task { await model.lockScreenAppeared() }
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActive)) { _ in
            Task { await model.appDidBecomeActive() }
        }
        .onReceive(NotificationCenter.default.publisher(for: Platform.willResignActive)) { _ in
            model.appWillResignActive()
        }
    }
}
