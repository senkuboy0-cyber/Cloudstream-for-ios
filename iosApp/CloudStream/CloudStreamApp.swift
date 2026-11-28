import SwiftUI
import Shared

@main
struct CloudStreamApp: App {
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
