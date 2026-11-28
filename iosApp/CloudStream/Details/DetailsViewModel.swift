import SwiftUI
import Shared

// Screen state holder for the details page: loads the metadata through the
// engine for extension providers (or the shared API for built-in ones) and
// keeps watch state, saved season and per-episode progress in sync.

@MainActor
final class DetailsViewModel: ObservableObject {
    enum State {
        case loading
        case loaded
        case failed(String)
    }

    @Published var state: State = .loading
    @Published var meta: MetaDetails?
    @Published var selectedSeason: Int = 1
    /// Episode keys currently flagged watched, keyed by "season:episode" or
    /// the raw data string when the source gave no numbers.
    @Published var watchedEpisodes: Set<String> = []
    /// Resume progress per episode data string: (positionMs, durationMs).
    @Published var progressByEpisode: [String: ProgressEntry] = [:]
    @Published var isBookmarked = false
    @Published var isWatched = false

    struct ProgressEntry {
        let positionMs: Int64
        let durationMs: Int64

        var fraction: Double {
            guard durationMs > 0 else { return 0 }
            return min(1, Double(positionMs) / Double(durationMs))
        }

        var isCompleted: Bool {
            durationMs > 0 && positionMs >= durationMs * 95 / 100
        }
    }

    let url: String
    let providerApiName: String
    private var parentId: Int = 0
    private(set) var isExtensionResult = false

    /// The parent id the player saves positions under.
    var parentIdForPlayer: Int { parentId }

    /// The episode id the player saves positions under for a given entry.
    func episodeIdForPlayer(_ episode: MetaVideo) -> Int {
        extensionEpisodeId(episode)
    }

    init(url: String, apiName: String, prefillTitle: String?) {
        self.url = url
        self.providerApiName = apiName
        // A prefill title is unused by the design (the hero carries the logo
        // or name), kept only so the push site stays simple.
        _ = prefillTitle
    }

    func load() {
        state = .loading
        Task { [weak self] in
            guard let self else { return }

            // Extension providers answer through the engine, not the shared API.
            if ExtensionStore.shared.hasProvider(named: self.providerApiName) {
                await self.loadFromExtension()
                return
            }

            do {
                let result = try await KotlinAsync.call { done in
                    Kotlin.shared.api.loadResultValue(url: self.url, apiName: self.providerApiName, completionHandler: done)
                }
                await MainActor.run {
                    if let error = result.error {
                        self.state = .failed(error)
                    } else if let response = result.response {
                        self.apply(MetaDetails(url: self.url, providerApiName: self.providerApiName, response: response))
                    } else {
                        self.state = .failed("Empty response")
                    }
                }
            } catch {
                await MainActor.run { self.state = .failed(error.localizedDescription) }
            }
        }
    }

    // MARK: Extension result (engine)

    private func loadFromExtension() async {
        do {
            let result = try await ExtensionStore.shared.loadResult(url: url, apiName: providerApiName)
            await MainActor.run {
                apply(MetaDetails(url: self.url, providerApiName: self.providerApiName, result: result))
            }
        } catch {
            await MainActor.run { state = .failed(error.localizedDescription) }
        }
    }

    @MainActor
    private func apply(_ details: MetaDetails) {
        let api = Kotlin.shared.api
        isExtensionResult = ExtensionStore.shared.hasProvider(named: providerApiName)
        parentId = Int(api.parentIdFor(url: url, name: details.name))
        meta = details

        if details.isSeries {
            let seasons = details.sortedSeasons
            let savedSeason = Int(api.getResultSeason(parentId: Int32(parentId)))
            selectedSeason = seasons.contains(savedSeason) ? savedSeason : (seasons.first ?? 1)
        }
        refreshWatchData()
        isBookmarked = api.isBookmarked(url: url, apiName: details.providerApiName)
        isWatched = Int(api.getWatchStateInternalId(url: url, apiName: details.providerApiName)) != 5
        state = .loaded
    }

    // MARK: Watch data

    /// Reloads per-episode watched flags and resume progress after playback.
    func refreshWatchData() {
        guard let details = meta else { return }
        let api = Kotlin.shared.api
        var watched: Set<String> = []
        var progress: [String: ProgressEntry] = [:]

        for episode in details.videos {
            let episodeId = extensionEpisodeId(episode)
            if api.getEpisodeWatchState(parentId: Int32(parentId), episodeId: Int32(episodeId)) == 1 {
                watched.insert(episode.id)
            }
            let saved = api.getViewPos(parentId: Int32(parentId), episodeId: Int32(episodeId))
            if let saved, saved.duration > 0 {
                progress[episode.id] = ProgressEntry(positionMs: saved.position, durationMs: saved.duration)
            }
        }

        watchedEpisodes = watched
        progressByEpisode = progress
    }

    /// The saved episode id for an entry. Extension results key positions on
    /// the episode number; the shared API keys them on a hash of the data
    /// string (its episodeCards convention) — both must match what the
    /// player saves so resume data stays consistent.
    private func extensionEpisodeId(_ episode: MetaVideo) -> Int {
        if isExtensionResult {
            return episode.episode ?? (episode.index + 1)
        }
        return episode.data.hashValue
    }

    func isEpisodeWatched(_ episode: MetaVideo) -> Bool {
        watchedEpisodes.contains(episode.id)
    }

    func progress(for episode: MetaVideo) -> ProgressEntry? {
        let entry = progressByEpisode[episode.id]
        return entry?.isCompleted == true ? nil : entry
    }

    func resumePosition(for episode: MetaVideo) -> Int64 {
        progressByEpisode[episode.id]?.positionMs ?? 0
    }

    // MARK: Actions

    func toggleBookmark() {
        guard let details = meta else { return }
        let api = Kotlin.shared.api
        if api.isBookmarked(url: url, apiName: details.providerApiName) {
            api.removeBookmark(url: url, apiName: details.providerApiName)
            isBookmarked = false
        } else {
            let type = details.isSeries ? 3 : 1 // TvSeries(3) / Movie(1)
            _ = api.toggleBookmark(
                name: details.name, url: url, apiName: details.providerApiName,
                typeInternalId: Int32(type), posterUrl: details.poster, year: 0
            )
            isBookmarked = true
        }
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    /// Toggles the whole title's watched flag (completed / none).
    func toggleWatched() {
        let api = Kotlin.shared.api
        if isWatched {
            api.setWatchState(url: url, apiName: meta?.providerApiName ?? providerApiName, stateInternalId: 5)
            isWatched = false
        } else {
            api.setWatchState(url: url, apiName: meta?.providerApiName ?? providerApiName, stateInternalId: 1)
            isWatched = true
        }
    }

    func markEpisodeWatched(_ episode: MetaVideo, watched: Bool) {
        let api = Kotlin.shared.api
        api.setEpisodeWatched(parentId: Int32(parentId), episodeId: Int32(extensionEpisodeId(episode)), watched: watched)
        if watched {
            watchedEpisodes.insert(episode.id)
        } else {
            watchedEpisodes.remove(episode.id)
        }
    }

    func markSeasonWatched(_ season: Int, watched: Bool) {
        guard let episodes = meta?.groupedEpisodes[season] else { return }
        for episode in episodes {
            markEpisodeWatched(episode, watched: watched)
        }
    }

    func selectSeason(_ season: Int) {
        selectedSeason = season
        Kotlin.shared.api.setResultSeason(parentId: Int32(parentId), season: Int32(season))
    }

    /// The episode the play button should start with: the saved one, else the
    /// first of the selected season.
    func defaultEpisode() -> MetaVideo? {
        guard let details = meta else { return nil }
        let savedEpisode = Int(Kotlin.shared.api.getResultEpisode(parentId: Int32(parentId)))
        let grouped = details.groupedEpisodes
        if savedEpisode > 0 {
            for (_, list) in grouped {
                if let match = list.first(where: { $0.episode == savedEpisode }) {
                    return match
                }
            }
        }
        return grouped[selectedSeason]?.first ?? details.videos.first
    }

    /// A random unwatched episode for the shuffle action.
    func shuffledEpisode() -> MetaVideo? {
        guard let details = meta else { return nil }
        let unwatched = details.videos.filter { !isEpisodeWatched($0) }
        let pool = unwatched.isEmpty ? details.videos : unwatched
        return pool.randomElement()
    }

    /// The engine data string that resolves playback for an entry.
    func playbackData(for episode: MetaVideo?) -> String? {
        guard let details = meta else { return nil }
        if let episode {
            return episode.data
        }
        return details.dataUrl ?? url
    }

    var episodesInSelectedSeason: [MetaVideo] {
        guard let details = meta else { return [] }
        return details.groupedEpisodes[selectedSeason] ?? []
    }
}
