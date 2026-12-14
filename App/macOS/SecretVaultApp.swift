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
                .frame(minWidth: 380, minHeight: 440)
                .background(WindowHardening(model: model))
                .onAppear { delegate.model = model }
        }
        .defaultSize(width: 1080, height: 720)
        .windowResizability(.contentMinSize)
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
            #if DEBUG
            if model.demo != nil { return }   // demo screenshots must not lock when the capture tool takes focus
            #endif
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
/// Debug demo mode (synthetic data only) allows capture and sets the window size for layout review.
struct WindowHardening: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { apply(to: view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        apply(to: nsView.window)
    }

    @MainActor
    private func apply(to window: NSWindow?) {
        guard let window else { return }
        #if DEBUG
        if let demo = model.demo {
            window.sharingType = .readOnly
            window.title = "Secret Vault — DEMO (test data, Touch ID simulated)"
            if let size = demo.windowSize, window.contentLayoutRect.size != size {
                window.setContentSize(size)
            }
            return
        }
        #endif
        window.sharingType = .none
    }
}
