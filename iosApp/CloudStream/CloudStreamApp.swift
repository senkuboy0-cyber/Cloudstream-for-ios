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
        }
    }
}
