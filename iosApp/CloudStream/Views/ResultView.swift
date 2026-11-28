import SwiftUI
import Shared

/// Port of ResultFragmentPhone + ResultViewModel2 (subset): header, plot,
/// tags, cast, actions, episode list with seasons, recommendations and the
/// watch state buttons.
@MainActor
final class ResultViewModel: ObservableObject {
    enum State {
        case loading
        case loaded
        case failed(String)
    }

    @Published var state: State = .loading
    @Published var title: String = ""
    @Published var apiName: String = ""
    @Published var posterUrl: String?
    @Published var backdropUrl: String?
    @Published var plot: String?
    @Published var metaLine: String?
    @Published var tags: [String] = []
    @Published var actors: [ActorData] = []
    @Published var isSeries = false
    @Published var episodes: [UIEpisode] = []
    @Published var seasons: [Int] = []
    @Published var selectedSeason: Int = 1
    @Published var recommendations: [HomeViewModel.UICard] = []
    @Published var watchStateInternalId: Int = 5
    @Published var isBookmarked = false
    /// True when this title comes from an extension provider (the CS3 engine).
    @Published private(set) var isExtensionResult = false
    /// The data string the engine needs to resolve links (movie dataUrl).
    @Published private(set) var extensionDataUrl: String?
    /// The title's logo art, shown on the player's loading screen.
    @Published private(set) var logoUrl: String?

    let url: String
    let providerApiName: String
    private var parentId: Int = 0
    private var response: LoadResponse?

    init(url: String, apiName: String, prefillTitle: String?) {
        self.url = url
        self.providerApiName = apiName
        self.title = prefillTitle ?? ""
        self.apiName = apiName
    }

    func load() {
        state = .loading
        Task { [weak self] in
            guard let self else { return }

            // Extension providers answer through the CS3 engine, not the
            // shared Kotlin API.
            if ExtensionStore.shared.hasProvider(named: self.providerApiName) {
                await self.loadFromExtension()
                return
            }

            do {
                let api = Kotlin.shared.api
                let result = try await KotlinAsync.call {
                    api.loadResultValue(url: self.url, apiName: self.providerApiName, completionHandler: $0)
                }

                await MainActor.run {
                    if let error = result.error {
                        self.state = .failed(error)
                        return
                    }
                    guard let response = result.response else {
                        self.state = .failed("Empty response")
                        return
                    }
                    self.apply(response: response)
                }
            } catch {
                await MainActor.run {
                    self.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    // MARK: Extension result (CS3 engine)

    private func loadFromExtension() async {
        do {
            let result = try await ExtensionStore.shared.loadResult(url: url, apiName: providerApiName)
            await MainActor.run {
                self.apply(extensionResult: result)
            }
        } catch {
            await MainActor.run {
                state = .failed(error.localizedDescription)
            }
        }
    }

    @MainActor
    private func apply(extensionResult result: ExtensionLoadResult) {
        let api = Kotlin.shared.api
        isExtensionResult = true
        parentId = Int(api.parentIdFor(url: url, name: result.name))

        title = result.name
        // The engine's load answer carries no apiName, so fall back to the
        // provider this screen was opened with — the player and the library
        // calls below both key on it.
        apiName = result.apiName.isEmpty ? providerApiName : result.apiName
        posterUrl = result.posterUrl
        backdropUrl = result.backgroundPosterUrl ?? result.posterUrl
        logoUrl = result.logoUrl
        plot = result.plot
        metaLine = result.metaLine
        tags = result.tags
        actors = []
        extensionDataUrl = result.dataUrl

        isSeries = result.isSeries

        if isSeries {
            episodes = result.episodes.enumerated().map { index, episode in
                let season = episode.season ?? 1
                let number = episode.episode ?? (index + 1)
                let episodeId = number
                return UIEpisode(
                    data: episode.data,
                    name: episode.name ?? "Episode \(number)",
                    season: season,
                    episode: number,
                    posterUrl: episode.posterUrl,
                    index: index,
                    watched: api.getEpisodeWatchState(parentId: Int32(parentId), episodeId: Int32(episodeId)) == 1,
                    progressPercent: 0,
                    episodeId: episodeId,
                    parentId: parentId
                )
            }
            let uniqueSeasons = Array(Set(episodes.map(\.season))).sorted()
            seasons = uniqueSeasons.isEmpty ? [1] : uniqueSeasons
            let savedSeason = Int(api.getResultSeason(parentId: Int32(parentId)))
            selectedSeason = seasons.contains(savedSeason) ? savedSeason : (seasons.first ?? 1)
        } else {
            episodes = []
            seasons = []
            selectedSeason = 1
        }

        recommendations = result.recommendations.map { rec in
            HomeViewModel.UICard(
                id: "\(rec.apiName)-\(rec.url)",
                name: rec.name,
                url: rec.url,
                apiName: rec.apiName,
                posterUrl: rec.posterUrl,
                typeInternalId: rec.typeInternalId,
                qualityLabel: rec.qualityLabel,
                scoreLabel: rec.scoreLabel
            )
        }

        watchStateInternalId = Int(api.getWatchStateInternalId(url: url, apiName: apiName))
        isBookmarked = api.isBookmarked(url: url, apiName: apiName)
        state = .loaded
    }

    @MainActor
    private func apply(response: LoadResponse) {
        let api = Kotlin.shared.api
        self.response = response
        parentId = Int(api.parentIdFor(url: url, name: response.name))

        title = response.name
        apiName = response.apiName
        posterUrl = response.posterUrl
        backdropUrl = response.backgroundPosterUrl ?? response.posterUrl
        logoUrl = response.logoUrl
        plot = response.plot
        metaLine = response.metaLine
        tags = response.swiftTags
        actors = response.swiftActors

        let typeInternalId = response.typeInternalId
        isSeries = TvSeriesBasedTypes.isEpisodeBased(typeInternalId: typeInternalId)

        if isSeries, let series = response as? TvSeriesLoadResponse {
            let episodesList = (series.episodes as? [Episode]) ?? []
            episodes = api.uiEpisodes(responseUrl: url, responseName: response.name, apiName: response.apiName, episodes: episodesList)
            let uniqueSeasons = Array(Set(episodes.map(\.season))).sorted()
            seasons = uniqueSeasons.isEmpty ? [1] : uniqueSeasons
            let savedSeason = Int(api.getResultSeason(parentId: Int32(parentId)))
            selectedSeason = seasons.contains(savedSeason) ? savedSeason : (seasons.first ?? 1)
        } else {
            episodes = []
            seasons = []
            selectedSeason = 1
        }

        recommendations = response.swiftRecommendations.map { rec in
            HomeViewModel.UICard(
                id: "\(rec.apiName)-\(rec.url)",
                name: rec.name,
                url: rec.url,
                apiName: rec.apiName,
                posterUrl: rec.posterUrl,
                typeInternalId: rec.typeInternalId,
                qualityLabel: rec.qualityLabel,
                scoreLabel: rec.scoreLabel
            )
        }

        watchStateInternalId = Int(api.getWatchStateInternalId(url: url, apiName: response.apiName))
        isBookmarked = api.isBookmarked(url: url, apiName: response.apiName)
        state = .loaded
    }

    // MARK: Actions

    func toggleBookmark() {
        let api = Kotlin.shared.api
        if api.isBookmarked(url: url, apiName: apiName) {
            api.removeBookmark(url: url, apiName: apiName)
            isBookmarked = false
        } else {
            let type = isSeries ? 3 : 1 // TvSeries(3) / Movie(1)
            _ = api.toggleBookmark(
                name: title, url: url, apiName: apiName,
                typeInternalId: Int32(type), posterUrl: posterUrl, year: 0
            )
            isBookmarked = true
        }
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    func setWatchState(_ internalId: Int) {
        let api = Kotlin.shared.api
        api.setWatchState(url: url, apiName: apiName, stateInternalId: Int32(internalId))
        watchStateInternalId = internalId
    }

    func selectSeason(_ season: Int) {
        selectedSeason = season
        Kotlin.shared.api.setResultSeason(parentId: Int32(parentId), season: Int32(season))
    }

    /// The episode the user should resume (saved episode or first in season).
    var defaultEpisode: UIEpisode? {
        let savedEpisode = Int(Kotlin.shared.api.getResultEpisode(parentId: Int32(parentId)))
        let inSeason = episodesInSelectedSeason
        if savedEpisode > 0, let saved = episodes.first(where: { $0.episode == savedEpisode }) {
            return saved
        }
        return inSeason.first ?? episodes.first
    }

    var episodesInSelectedSeason: [UIEpisode] {
        let filtered = episodes.filter { $0.season == selectedSeason }
        return filtered.isEmpty ? episodes : filtered
    }

    /// Saved resume position for an episode in ms.
    func resumePosition(for episode: UIEpisode) -> Int64 {
        let saved = Kotlin.shared.api.getViewPos(parentId: Int32(episode.parentId), episodeId: Int32(episode.episodeId))
        return saved?.position ?? 0
    }

    func markEpisodeWatched(_ episode: UIEpisode, watched: Bool) {
        Kotlin.shared.api.setEpisodeWatched(parentId: Int32(episode.parentId), episodeId: Int32(episode.episodeId), watched: watched)
        if let index = episodes.firstIndex(where: { $0.id == episode.id }) {
            episodes[index].watched = watched
        }
    }
}

/// Helper for TvType semantics without exposing the enum to Swift.
enum TvSeriesBasedTypes {
    static func isEpisodeBased(typeInternalId: Int) -> Bool {
        // TvSeries(3), Cartoon(4), Anime(5), AsianDrama(9)
        return [3, 4, 5, 9].contains(typeInternalId)
    }
}

struct ResultView: View {
    @EnvironmentObject var theme: ThemeManager
    @StateObject private var viewModel: ResultViewModel
    @State private var plotExpanded = false
    @State private var playerConfig: PlayerConfig?
    @State private var watchStateMenuOpen = false

    init(url: String, apiName: String, prefillTitle: String? = nil) {
        _viewModel = StateObject(wrappedValue: ResultViewModel(url: url, apiName: apiName, prefillTitle: prefillTitle))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                LoadingView(text: "Loading...")
            case .failed(let message):
                ErrorStateView(message: message) {
                    viewModel.load()
                }
            case .loaded:
                loadedContent
            }
        }
        .cloudStreamBackground(theme.scheme)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if case .loading = viewModel.state {
                viewModel.load()
            }
        }
        .fullScreenCover(item: $playerConfig) { config in
            PlayerView(config: config)
                .onDisappear {
                    // Refresh watch states when the player closes.
                    viewModel.load()
                }
        }
    }

    // MARK: Loaded content

    private var loadedContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                actions
                if viewModel.isSeries {
                    episodesSection
                }
                if !viewModel.recommendations.isEmpty {
                    recommendationsSection
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                AsyncPosterImage(url: viewModel.backdropUrl ?? viewModel.posterUrl)
                    .frame(height: 190)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, theme.scheme.blackBackground.opacity(0.9)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    )

                HStack(alignment: .bottom, spacing: 12) {
                    AsyncPosterImage(url: viewModel.posterUrl)
                        .frame(width: 86, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(radius: 6)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewModel.title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(theme.scheme.textColor)
                            .lineLimit(3)

                        Text(viewModel.apiName)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(theme.scheme.accent.opacity(0.85))
                            .foregroundColor(.white)
                            .clipShape(Capsule())

                        if let meta = viewModel.metaLine {
                            Text(meta)
                                .font(.system(size: 12))
                                .foregroundColor(theme.scheme.grayTextColor)
                        }
                    }
                }
                .padding(12)
            }
            .frame(height: 190)

            if !viewModel.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(viewModel.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 11))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(theme.scheme.boxItemBackground)
                                .foregroundColor(theme.scheme.grayTextColor)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            if let plot = viewModel.plot, !plot.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Synopsis")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(theme.scheme.textColor)
                        .padding(.horizontal, 16)

                    Text(plot)
                        .font(.system(size: 13))
                        .foregroundColor(theme.scheme.grayTextColor)
                        .lineLimit(plotExpanded ? nil : 3)
                        .padding(.horizontal, 16)

                    Button(plotExpanded ? "Show less" : "Show more") {
                        withAnimation {
                            plotExpanded.toggle()
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.scheme.accent)
                    .padding(.horizontal, 16)
                }
            }

            if !viewModel.actors.isEmpty {
                HomeRowView(title: "Cast") {
                    ForEach(Array(viewModel.actors.prefix(12).enumerated()), id: \.offset) { _, actorData in
                        VStack(spacing: 4) {
                            AsyncPosterImage(url: actorData.actor.image)
                                .frame(width: 62, height: 62)
                                .clipShape(Circle())
                                .background(
                                    Circle().fill(theme.scheme.boxItemBackground)
                                )
                            Text(actorData.actor.name)
                                .font(.system(size: 10))
                                .foregroundColor(theme.scheme.textColor)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: 70)
                        }
                    }
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            PrimaryButton(
                title: resumeButtonTitle,
                icon: "play.fill"
            ) {
                play(viewModel.defaultEpisode)
            }

            HStack(spacing: 12) {
                actionButton(
                    icon: viewModel.isBookmarked ? "bookmark.fill" : "bookmark",
                    label: "Bookmark",
                    active: viewModel.isBookmarked
                ) {
                    viewModel.toggleBookmark()
                }

                actionButton(
                    icon: viewModel.watchStateInternalId == 5 ? "eye" : "eye.fill",
                    label: "Watch state",
                    active: viewModel.watchStateInternalId != 5
                ) {
                    watchStateMenuOpen = true
                }
                .confirmationDialog("Watch state", isPresented: $watchStateMenuOpen, titleVisibility: .visible) {
                    Button("Watching") { viewModel.setWatchState(0) }
                    Button("Completed") { viewModel.setWatchState(1) }
                    Button("On hold") { viewModel.setWatchState(2) }
                    Button("Dropped") { viewModel.setWatchState(3) }
                    Button("Plan to watch") { viewModel.setWatchState(4) }
                    Button("None", role: .destructive) { viewModel.setWatchState(5) }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var resumeButtonTitle: String {
        if viewModel.isSeries {
            if let episode = viewModel.defaultEpisode {
                return (episode.progressPercent > 0 && episode.progressPercent < 95)
                    ? "Resume S\(episode.season):E\(episode.episode)"
                    : "Play S\(episode.season):E\(episode.episode)"
            }
            return "Play"
        }
        return "Play"
    }

    private func actionButton(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                Text(label)
                    .font(.system(size: 10))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(active ? theme.scheme.accent.opacity(0.25) : theme.scheme.boxItemBackground)
            .foregroundColor(active ? theme.scheme.accent : theme.scheme.textColor)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: Episodes

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Episodes")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(theme.scheme.textColor)

                Spacer()

                if viewModel.seasons.count > 1 {
                    Menu {
                        ForEach(viewModel.seasons, id: \.self) { season in
                            Button(season == 0 ? "Specials" : "Season \(season)") {
                                viewModel.selectSeason(season)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(viewModel.selectedSeason == 0 ? "Specials" : "Season \(viewModel.selectedSeason)")
                                .font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(theme.scheme.accent)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 16)

            ForEach(Array(viewModel.episodesInSelectedSeason.enumerated()), id: \.element.id) { _, episode in
                Button {
                    play(episode)
                } label: {
                    episodeRow(episode)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(episode.watched ? "Mark as unwatched" : "Mark as watched") {
                        viewModel.markEpisodeWatched(episode, watched: !episode.watched)
                    }
                }
            }
        }
    }

    private func episodeRow(_ episode: UIEpisode) -> some View {
        HStack(spacing: 12) {
            ZStack {
                AsyncPosterImage(url: episode.posterUrl ?? viewModel.posterUrl)
                    .frame(width: 96, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .background(RoundedRectangle(cornerRadius: 8).fill(theme.scheme.boxItemBackground))

                Image(systemName: "play.fill")
                    .font(.system(size: 15))
                    .foregroundColor(.white)
                    .shadow(radius: 3)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("S\(episode.season):E\(episode.episode)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(theme.scheme.accent)

                Text(episode.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(theme.scheme.textColor)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if episode.progressPercent > 0 && episode.progressPercent < 95 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.scheme.iconGrayBackground).frame(height: 3)
                            Capsule().fill(theme.scheme.accent)
                                .frame(width: geo.size.width * CGFloat(episode.progressPercent) / 100, height: 3)
                        }
                    }
                    .frame(height: 3)
                }
            }

            Spacer()

            Image(systemName: episode.watched ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundColor(episode.watched ? theme.scheme.accent : theme.scheme.grayTextColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: Recommendations

    private var recommendationsSection: some View {
        HomeRowView(title: "More like this") {
            ForEach(viewModel.recommendations) { card in
                NavigationLink(destination: ResultView(url: card.url, apiName: card.apiName, prefillTitle: card.name)) {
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
    }

    // MARK: Player launch

    private func play(_ episode: UIEpisode?) {
        let startPosition: Int64
        if let episode {
            startPosition = viewModel.resumePosition(for: episode)
        } else {
            startPosition = 0
        }

        // Extension providers resolve links through the engine with a data
        // string: the episode's data, or the movie's dataUrl. When the load
        // answer had neither (a movie mapped without dataUrl), fall back to
        // the title's page URL — many providers accept it as their data.
        let extensionData: String?
        if viewModel.isExtensionResult {
            extensionData = episode?.data ?? viewModel.extensionDataUrl ?? viewModel.url
        } else {
            extensionData = nil
        }

        playerConfig = PlayerConfig(
            resultUrl: viewModel.url,
            apiName: viewModel.apiName,
            resultName: viewModel.title,
            posterUrl: viewModel.posterUrl,
            backdropUrl: viewModel.backdropUrl,
            logoUrl: viewModel.logoUrl,
            episodes: viewModel.isSeries ? viewModel.episodes : [],
            startIndex: episode.map { current in
                viewModel.episodes.firstIndex(where: { $0.id == current.id }) ?? 0
            } ?? 0,
            resumePositionMs: startPosition,
            directUrl: nil,
            extensionData: extensionData
        )
    }
}

extension Notification.Name {
    static let libraryChanged = Notification.Name("library_changed")
}
