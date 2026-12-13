import AppKit
import SecretVaultApple
import SecretVaultCore
import SwiftUI

@main
struct SecretVaultApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Secret Vault", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 780, minHeight: 500)
                .background(WindowHardening())
                .onAppear { delegate.model = model }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Vault") {
                Button("Lock Now") { model.lock() }
                    .keyboardShortcut("l", modifiers: [.command, .control])
                    .disabled(model.state != .unlocked)
            }
        }
    }
}

/// Locks on deactivation, hide, minimise, screen lock, sleep and session switch (AUTH-04),
/// and clears our clipboard item on quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var activityMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appDeactivated), name: NSApplication.didResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDeactivated), name: NSApplication.didHideNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDeactivated), name: NSWindow.didMiniaturizeNotification, object: nil)

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(self, selector: #selector(systemLocked), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(systemLocked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)

        activityMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.model?.noteActivity() }
            return event
        }
    }

    @objc private func appDeactivated() {
        MainActor.assumeIsolated {
            guard let model, model.state == .unlocked, !model.isInteractingWithSystemUI else { return }
            model.lock(.backgrounded)
        }
    }

    @objc private func systemLocked() {
        // Distributed/workspace notifications may arrive off the main thread.
        Task { @MainActor [weak self] in
            guard let model = self?.model, model.state == .unlocked else { return }
            model.lock(.systemLocked)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            _ = SecureClipboard.shared.clearIfStillOwned()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Excludes the window from screenshots and screen sharing by other apps.
struct WindowHardening: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { view.window?.sharingType = .none }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.window?.sharingType = .none
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            switch model.state {
            case .noVault:
                OnboardingView()
            case .locked, .authenticating:
                LockedView()
            case .unlocked:
                MainView()
            case .recoveryRequired(let message):
                RecoveryView(title: "Recovery required", message: message, isIntegrity: false)
            case .integrityError(let message):
                RecoveryView(title: "The vault failed its integrity check", message: message, isIntegrity: true)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16)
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
    }
}

struct LockedView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Secret Vault is locked").font(.title2.weight(.semibold))
            Text("Unlocking needs Touch ID. Your Mac password can't unlock the vault.")
                .foregroundStyle(.secondary)
            Button {
                Task { await model.unlock() }
            } label: {
                Label("Unlock with Touch ID", systemImage: "touchid").frame(minWidth: 200)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(model.busy)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
