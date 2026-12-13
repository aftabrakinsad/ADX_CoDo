import SecretVaultApple
import SecretVaultCore
import SwiftUI
import UIKit

@main
struct SecretVaultApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    _ = SecureClipboard.shared.clearIfStillOwned()
                }
        }
    }
}
