import SwiftUI
import Shared

/// Port of HomeFragment + HomeViewModel: continue watching row, bookmarks row
/// and one row per provider main page, all matching the Android home layout.
@MainActor
final class HomeViewModel: ObservableObject {
    enum LoadState {
        case loading
        case loaded
        case failed(String)
    }

    @Published var state: LoadState = .loading
    @Published var rows: [HomeRowData] = []
    @Published var resumeCards: [UIResumeCard] = []
    @Published var bookmarks: [UILibraryCard] = []

    struct HomeRowData: Identifiable {
        let id: String
        let title: String
        let apiName: String
        let cards: [UICard]
    }

    struct UICard: Identifiable {
        let id: String
        let name: String
        let url: String
        let apiName: String
        let posterUrl: String?
        let typeInternalId: Int
        let qualityLabel: String?
        let scoreLabel: String?
    }

    private var loadTask: Task<Void, Never>?

    func load(force: Bool = false) {
        if case .loaded = state, !force { return }
        loadTask?.cancel()

        state = .loading
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let api = Kotlin.shared.api
                let result = try await KotlinAsync.call { api.getHomeRows(completionHandler: $0) }

                let homeRows = (result.rows as? [HomeRow]) ?? []
                let mapped: [HomeRowData] = homeRows.map { row in
                    let cards = ((row.items as? [SearchResponse]) ?? []).map { card in
                        UICard(
                            id: "\(card.apiName)-\(card.url)",
                            name: card.name,
                            url: card.url,
                            apiName: card.apiName,
                            posterUrl: card.posterUrl,
                            typeInternalId: card.typeInternalId,
                            qualityLabel: card.qualityLabel,
                            scoreLabel: card.scoreLabel
                        )
                    }
                    return HomeRowData(
                        id: "\(row.apiName)-\(row.title)",
                        title: row.title,
                        apiName: row.apiName,
                        cards: cards
                    )
                }.filter { !$0.cards.isEmpty }

                // Extension providers add their own home rows after the
                // built-in ones, keeping the same layout.
                let extensionRows = await ExtensionStore.shared.homeRows()
                let knownIds = Set(mapped.map(\.id))
                let merged = mapped + extensionRows.filter { !knownIds.contains($0.id) }

                await MainActor.run {
                    self.rows = merged
                    self.resumeCards = api.uiResumeCards()
                    self.bookmarks = api.uiBookmarkCards()
                    self.state = .loaded
                }
            } catch {
                await MainActor.run {
                    self.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    func refreshLibraryData() {
        let api = Kotlin.shared.api
        resumeCards = api.uiResumeCards()
        bookmarks = api.uiBookmarkCards()
    }
}

struct HomeView: View {
    @EnvironmentObject var theme: ThemeManager
    @StateObject private var viewModel = HomeViewModel()

    var body: some View {
        NavigationView {
            Group {
                switch viewModel.state {
                case .loading:
                    LoadingView()
                case .failed(let message):
                    ErrorStateView(message: message) {
                        viewModel.load(force: true)
                    }
                case .loaded:
                    content
                }
            }
            .cloudStreamBackground(theme.scheme)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onAppear {
            viewModel.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryChanged)) { _ in
            viewModel.refreshLibraryData()
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !viewModel.resumeCards.isEmpty {
                        HomeRowView(title: "Continue Watching") {
                            ForEach(viewModel.resumeCards) { card in
                                NavigationLink(destination: DetailsScreen(url: card.url, apiName: card.apiName, prefillTitle: card.name)) {
                                    PosterCard(
                                        title: card.name,
                                        subtitle: card.episode > 0
                                            ? (card.season > 0 ? "S\(card.season):E\(card.episode)" : "E\(card.episode)")
                                            : nil,
                                        posterUrl: card.posterUrl,
                                        progress: card.progress,
                                        badge: nil
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !viewModel.bookmarks.isEmpty {
                        HomeRowView(title: "Bookmarks") {
                            ForEach(viewModel.bookmarks) { card in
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
                            }
                        }
                    }

                    ForEach(viewModel.rows) { row in
                        HomeRowView(title: row.title) {
                            ForEach(row.cards) { card in
                                NavigationLink(destination: DetailsScreen(url: card.url, apiName: card.apiName, prefillTitle: card.name)) {
                                    PosterCard(
                                        title: card.name,
                                        subtitle: subtitle(for: card),
                                        posterUrl: card.posterUrl,
                                        progress: nil,
                                        badge: card.qualityLabel
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if viewModel.rows.isEmpty {
                        VStack(spacing: 10) {
                            Text("No providers have a home page")
                                .font(.system(size: 14))
                                .foregroundColor(theme.scheme.grayTextColor)
                            Text("Enable providers in Settings > Providers")
                                .font(.system(size: 12))
                                .foregroundColor(theme.scheme.grayTextColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .refreshable {
                viewModel.load(force: true)
            }
        }
    }

    private func subtitle(for card: HomeViewModel.UICard) -> String? {
        var parts: [String] = []
        if let score = card.scoreLabel { parts.append(score) }
        if let quality = card.qualityLabel { parts.append(quality) }
        parts.append(card.apiName)
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    /// Top app bar with the CloudStream logo and settings action.
    private var topBar: some View {
        HStack {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 22))
                .foregroundColor(theme.scheme.accent)
            Text("CloudStream")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(theme.scheme.textColor)
            Spacer()
            NavigationLink(destination: SettingsView()) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18))
                    .foregroundColor(theme.scheme.textColor)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
