import SwiftUI
import Shared
import UIKit

/// Reports the app-wide orientation mask; the player narrows it to
/// landscape while it is on screen (see OrientationManager).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.mask
    }
}

@main
struct CloudStreamApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var theme = ThemeManager.shared

    init() {
        Kotlin.shared.setup()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .environmentObject(theme)
                .task {
                    // Warm the extension engine in the background when there
                    // are installed extensions, so the first search does not
                    // wait for the VM to start.
                    await ExtensionStore.shared.warmUp()
                }
        }
    }
}
