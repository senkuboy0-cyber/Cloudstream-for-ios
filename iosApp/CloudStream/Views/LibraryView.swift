import SwiftUI
import Shared

/// Port of LibraryFragment: bookmarks / subscriptions / favorites tabs.
struct LibraryView: View {
    @EnvironmentObject var theme: ThemeManager
    @State private var selectedTab = 0
    @State private var bookmarkCards: [UILibraryCard] = []
    @State private var subscriptionCards: [UILibraryCard] = []
    @State private var favoriteCards: [UILibraryCard] = []

    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 10)]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Library", selection: $selectedTab) {
                    Text("Bookmarks").tag(0)
                    Text("Subscribed").tag(1)
                    Text("Favorites").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(16)

                ScrollView {
                    let cards = cardsForTab
                    if cards.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 36))
                                .foregroundColor(theme.scheme.grayTextColor)
                            Text(emptyText)
                                .font(.system(size: 14))
                                .foregroundColor(theme.scheme.grayTextColor)
                        }
                        .padding(.top, 100)
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(cards) { card in
                                NavigationLink(destination: DetailsScreen(url: card.url, apiName: card.apiName, prefillTitle: card.name)) {
                                    PosterCard(
                                        title: card.name,
                                        subtitle: card.apiName,
                                        posterUrl: card.posterUrl,
                                        progress: nil,
                                        badge: nil
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Remove", role: .destructive) {
                                        remove(card)
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }
                .refreshable {
                    reload()
                }
            }
            .cloudStreamBackground(theme.scheme)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onAppear {
            reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryChanged)) { _ in
            reload()
        }
    }

    private var cardsForTab: [UILibraryCard] {
        switch selectedTab {
        case 0: return bookmarkCards
        case 1: return subscriptionCards
        default: return favoriteCards
        }
    }

    private var emptyText: String {
        switch selectedTab {
        case 0: return "No bookmarks yet"
        case 1: return "No subscriptions yet"
        default: return "No favorites yet"
        }
    }

    private func reload() {
        let api = Kotlin.shared.api
        bookmarkCards = api.uiBookmarkCards()
        subscriptionCards = api.uiSubscriptionCards()
        favoriteCards = api.uiFavoriteCards()
    }

    private func remove(_ card: UILibraryCard) {
        let api = Kotlin.shared.api
        switch selectedTab {
        case 0: _ = api.removeBookmark(url: card.url, apiName: card.apiName)
        case 1: _ = api.removeSubscription(url: card.url, apiName: card.apiName)
        default: break
        }
        reload()
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }
}
