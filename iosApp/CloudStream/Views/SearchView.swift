import SwiftUI
import Shared

/// Port of SearchFragment + SearchViewModel: search bar, provider search with
/// debounce, results grid and search history stored through the shared
/// DataStore.
@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = ""
    @Published var results: [HomeViewModel.UICard] = []
    @Published var isSearching = false
    @Published var searchedOnce = false

    private var searchTask: Task<Void, Never>?

    func search(query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            searchedOnce = false
            isSearching = false
            return
        }

        isSearching = true
        searchTask = Task { [weak self] in
            // Debounce like the Android search (400 ms).
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }

            do {
                let api = Kotlin.shared.api
                let result = try await KotlinAsync.call { api.searchAll(query: trimmed, completionHandler: $0) }
                let items = (result.items as? [SearchResponse]) ?? []
                var cards = items.map { card in
                    HomeViewModel.UICard(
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

                // Extension providers answer in parallel with the built-in one.
                let extensionCards = await ExtensionStore.shared.searchAll(query: trimmed)
                let existing = Set(cards.map(\.id))
                cards += extensionCards.filter { !existing.contains($0.id) }

                await MainActor.run {
                    self.results = cards
                    self.isSearching = false
                    self.searchedOnce = true
                    self.addToHistory(trimmed)
                }
            } catch {
                await MainActor.run {
                    self.results = []
                    self.isSearching = false
                    self.searchedOnce = true
                }
            }
        }
    }

    // Search history lives in the Kotlin DataStore (same keys as Android).

    func history() -> [String] {
        Kotlin.shared.api.searchHistory()
    }

    private func addToHistory(_ query: String) {
        Kotlin.shared.api.addSearchHistory(query: query)
    }

    func clearHistory() {
        Kotlin.shared.api.clearSearchHistory()
    }
}

struct SearchView: View {
    @EnvironmentObject var theme: ThemeManager
    @StateObject private var viewModel = SearchViewModel()

    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 10)]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                searchBar

                ScrollView {
                    if viewModel.isSearching {
                        LoadingView(text: "Searching...")
                    } else if viewModel.results.isEmpty && viewModel.searchedOnce {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 36))
                                .foregroundColor(theme.scheme.grayTextColor)
                            Text("No results found")
                                .font(.system(size: 14))
                                .foregroundColor(theme.scheme.grayTextColor)
                        }
                        .padding(.top, 80)
                    } else if viewModel.results.isEmpty {
                        historySection
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(viewModel.results) { card in
                                NavigationLink(destination: DetailsScreen(url: card.url, apiName: card.apiName, prefillTitle: card.name)) {
                                    PosterCard(
                                        title: card.name,
                                        subtitle: card.apiName,
                                        posterUrl: card.posterUrl,
                                        progress: nil,
                                        badge: card.qualityLabel
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .cloudStreamBackground(theme.scheme)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onSubmit {
            viewModel.search(query: viewModel.query)
        }
    }

    /// Rounded search field — colorSearch #303135 like the Android app.
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(theme.scheme.grayTextColor)
            TextField("Search...", text: $viewModel.query)
                .foregroundColor(theme.scheme.textColor)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    viewModel.search(query: viewModel.query)
                }
            if !viewModel.query.isEmpty {
                Button(action: {
                    viewModel.query = ""
                    viewModel.search(query: "")
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.scheme.searchBarBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            let history = viewModel.history()
            if !history.isEmpty {
                HStack {
                    Text("Recent searches")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(theme.scheme.textColor)
                    Spacer()
                    Button("Clear") {
                        viewModel.clearHistory()
                        viewModel.objectWillChange.send()
                    }
                    .font(.system(size: 12))
                    .foregroundColor(theme.scheme.accent)
                }
                .padding(.horizontal, 16)

                ForEach(history, id: \.self) { item in
                    Button(action: {
                        viewModel.query = item
                        viewModel.search(query: item)
                    }) {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundColor(theme.scheme.grayTextColor)
                            Text(item)
                                .foregroundColor(theme.scheme.textColor)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .padding(.top, 12)
    }
}
