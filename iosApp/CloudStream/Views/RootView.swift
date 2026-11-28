import SwiftUI

/// Root screen: bottom navigation with Home / Search / Library / Downloads /
/// Settings — mirrors res/menu/bottom_nav_menu.xml of the Android app.
struct RootView: View {
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var extensionStore = ExtensionStore.shared
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: tabSelection) {
            HomeView()
                .tabItem {
                    Label("Home", systemImage: "house.fill")
                }
                .tag(0)

            SearchView()
                .tabItem {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .tag(1)

            LibraryView()
                .tabItem {
                    Label("Library", systemImage: "books.vertical.fill")
                }
                .tag(2)

            DownloadsView()
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle.fill")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(4)
        }
        .accentColor(theme.scheme.accent)
        .onAppear(perform: styleTabBar)
        // Extension screens (a settings screen, or a window an extension
        // shows while the person waits on it) render over every tab.
        .sheet(item: $extensionStore.extensionScreen, onDismiss: {
            Task { await extensionStore.userDismissedScreen() }
        }) { screen in
            ExtensionScreenView(screen: screen)
                .environmentObject(theme)
        }
    }

    private var tabSelection: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                selectedTab = newValue
                styleTabBar()
            }
        )
    }

    private func styleTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(theme.scheme.blackBackground)

        let itemAppearance = UITabBarItemAppearance()
        itemAppearance.normal.iconColor = UIColor(theme.scheme.grayTextColor)
        itemAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor(theme.scheme.grayTextColor)]
        itemAppearance.selected.iconColor = UIColor(theme.scheme.accent)
        itemAppearance.selected.titleTextAttributes = [.foregroundColor: UIColor(theme.scheme.accent)]

        appearance.stackedLayoutAppearance = itemAppearance
        appearance.inlineLayoutAppearance = itemAppearance
        appearance.compactInlineLayoutAppearance = itemAppearance

        UITabBar.appearance().standardAppearance = appearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }
}

extension View {
    /// Standard CloudStream screen background.
    func cloudStreamBackground(_ scheme: CloudStreamColorScheme) -> some View {
        background(scheme.blackBackground.ignoresSafeArea())
    }
}
