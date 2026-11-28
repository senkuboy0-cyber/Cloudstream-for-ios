import AVFoundation
import Combine
import Foundation
import Shared
import SwiftUI

/// Player configuration passed from the result screen.
struct PlayerConfig: Identifiable {
    let resultUrl: String?
    let apiName: String?
    let resultName: String
    let posterUrl: String?
    let episodes: [UIEpisode]
    let startIndex: Int
    let resumePositionMs: Int64
    let directUrl: URL?
    /// CS3 engine data string when the source is an extension provider.
    let extensionData: String?

    init(
        resultUrl: String?,
        apiName: String?,
        resultName: String,
        posterUrl: String?,
        episodes: [UIEpisode],
        startIndex: Int,
        resumePositionMs: Int64,
        directUrl: URL? = nil,
        extensionData: String? = nil
    ) {
        self.resultUrl = resultUrl
        self.apiName = apiName
        self.resultName = resultName
        self.posterUrl = posterUrl
        self.episodes = episodes
        self.startIndex = startIndex
        self.resumePositionMs = resumePositionMs
        self.directUrl = directUrl
        self.extensionData = extensionData
    }

    var id: String {
        directUrl?.absoluteString ?? "\(resultUrl ?? "unknown")-\(startIndex)"
    }

    static func direct(url: URL, title: String) -> PlayerConfig {
        PlayerConfig(
            resultUrl: nil,
            apiName: nil,
            resultName: title,
            posterUrl: nil,
            episodes: [],
            startIndex: 0,
            resumePositionMs: 0,
            directUrl: url
        )
    }
}

/// The AVPlayer engine — iOS replacement for CS3IPlayer (ExoPlayer).
/// Implements the same behaviours: source/mirror switching, resume, speed,
/// external subtitles, next-episode handling and progress persistence.
final class PlayerViewModel: ObservableObject {
    enum Phase: Equatable {
        case loadingLinks
        case ready
        case buffering
        case failed(String)
    }

    // Published UI state
    @Published var phase: Phase = .loadingLinks
    @Published var links: [UILink] = []
    @Published var currentLinkIndex: Int = 0
    @Published var subtitles: [UISubtitle] = []
    @Published var selectedSubtitle: UISubtitle?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isBuffering = false
    @Published var controlsVisible = true
    @Published var speed: Float = 1.0
    @Published var currentCue: SubtitleCue?
    @Published var currentEpisodeIndex: Int = 0
    @Published var episodeTitle: String = ""

    let player = AVPlayer()
    private var timeObserver: Any?
    private var rateObservation: NSKeyValueObservation?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var progressSaveTimer: Timer?
    private var cueTimer: Timer?

    let config: PlayerConfig
    private let api: CloudStreamApi
    private var subtitlesCues: [SubtitleCue] = []
    private var seekedToResume = false
    private var lastSavedPosition: Double = 0

    var isSeries: Bool { !config.episodes.isEmpty }
    var hasPreviousEpisode: Bool { isSeries && currentEpisodeIndex > 0 }
    var hasNextEpisode: Bool { isSeries && currentEpisodeIndex < config.episodes.count - 1 }

    init(config: PlayerConfig) {
        self.config = config
        self.api = Kotlin.shared.api
        self.speed = config.directUrl == nil ? api.settings.defaultPlaybackSpeed : 1.0
        self.currentEpisodeIndex = min(max(0, config.startIndex), max(0, config.episodes.count - 1))

        player.allowsExternalPlayback = true
        setupObservers()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        rateObservation?.invalidate()
        statusObservation?.invalidate()
        progressSaveTimer?.invalidate()
        cueTimer?.invalidate()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        saveProgress(force: true)
    }

    func start() {
        if let direct = config.directUrl {
            episodeTitle = config.resultName
            loadPlayerItem(url: direct, headers: [:], referer: nil, resumeMs: config.resumePositionMs)
            phase = .ready
        } else {
            resolveLinks()
        }
    }

    // MARK: Link resolution (port of RepoLinkGenerator)

    func resolveLinks() {
        phase = .loadingLinks

        guard let resultUrl = config.resultUrl, let apiName = config.apiName else {
            phase = .failed("Missing source information")
            return
        }

        let episode: UIEpisode? = isSeries ? config.episodes[currentEpisodeIndex] : nil
        episodeTitle = episode.map { "S\($0.season):E\($0.episode) - \($0.name)" } ?? config.resultName

        Task { [weak self] in
            guard let self else { return }
            do {
                // Extension results always resolve through the CS3 engine —
                // the shared Kotlin API knows nothing about them, so falling
                // back to it can only end in "no links". A missing provider
                // (uninstalled, engine restarting) surfaces as an error.
                let extensionSource: (String, String)? = await MainActor.run {
                    self.config.extensionData.map { ($0, apiName) }
                }
                if let (extensionData, extensionApiName) = extensionSource {
                    let extensionResult = try await ExtensionStore.shared.loadLinksFor(
                        apiName: extensionApiName, data: extensionData
                    )
                    let normalized = extensionResult.links.map { link in
                        UILink(
                            url: link.url,
                            name: link.name.isEmpty ? link.source : link.name,
                            referer: link.referer,
                            quality: link.quality,
                            isM3u8: link.isM3u8,
                            isDash: link.isDash,
                            headers: link.headers
                        )
                    }
                    let subs = extensionResult.subtitles.map { UISubtitle(lang: $0.lang, url: $0.url) }
                    // AVPlayer cannot play DASH — filter it out unless it is
                    // the only option.
                    let playable = normalized.filter { !$0.isDash }
                    let effective = playable.isEmpty ? normalized : playable
                    if effective.isEmpty {
                        // The extension came back with nothing: prefer its own
                        // explanation over a generic one.
                        if let reason = extensionResult.error, !reason.isEmpty {
                            throw ExtensionStoreError.linksFailed(reason)
                        }
                        if !extensionResult.completed {
                            throw ExtensionStoreError.linksFailed(
                                "The extension took too long to load sources"
                            )
                        }
                    }
                    await self.applyLinks(effective, subtitles: subs)
                    return
                }

                let result = try await KotlinAsync.call {
                    self.api.loadMedia(
                        url: resultUrl,
                        apiName: apiName,
                        episodeData: episode?.data ?? resultUrl,
                        completionHandler: $0
                    )
                }

                var normalized = CloudStreamApi.normalizeLinks(result)
                let subs = CloudStreamApi.normalizeSubtitles(result)

                // AVPlayer cannot play DASH — filter it out unless it is the
                // only option.
                let playable = normalized.filter { !$0.isDash }
                if !playable.isEmpty {
                    normalized = playable
                }

                await self.applyLinks(normalized, subtitles: subs)
            } catch {
                await MainActor.run {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    @MainActor
    private func applyLinks(_ normalized: [UILink], subtitles subs: [UISubtitle]) {
        subtitles = subs
        if normalized.isEmpty {
            phase = .failed("No playable links found for this source")
            return
        }
        links = normalized
        // Prefer HLS (adaptive) then direct video, highest quality first.
        let preferred = normalized.first { $0.isM3u8 }
            ?? normalized.first { !$0.isDash && !$0.isM3u8 }
            ?? normalized.first
        if let preferred, let index = normalized.firstIndex(of: preferred) {
            currentLinkIndex = index
        }
        phase = .ready
        startPlayback()
    }

    func startPlayback() {
        guard currentLinkIndex < links.count else { return }
        let link = links[currentLinkIndex]

        var headers = link.headers
        if !link.referer.isEmpty {
            headers["Referer"] = link.referer
        }

        guard let url = Self.playbackURL(link.url) else {
            phase = .failed("Invalid stream URL")
            return
        }

        let resumeMs: Int64
        if isSeries {
            let episode = config.episodes[currentEpisodeIndex]
            let saved = api.getViewPos(parentId: Int32(episode.parentId), episodeId: Int32(episode.episodeId))
            resumeMs = saved?.position ?? 0
        } else {
            // Movies resume from their Continue-watching entry.
            resumeMs = config.resumePositionMs > 0 ? config.resumePositionMs : savedMoviePositionMs()
        }

        seekedToResume = resumeMs > 30_000
        loadPlayerItem(url: url, headers: headers, referer: link.referer, resumeMs: resumeMs)
    }

    private func loadPlayerItem(url: URL, headers: [String: String], referer: String?, resumeMs: Int64) {
        phase = .buffering
        currentTime = 0
        duration = 0
        currentCue = nil

        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: url)
        } else {
            // Pass request headers (Referer / User-Agent / cookies) to the
            // underlying AVFoundation request — equivalent to the ExoPlayer
            // DefaultHttpDataSource headers on Android.
            asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
            )
        }

        let item = AVPlayerItem(asset: asset)
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                switch item.status {
                case .readyToPlay:
                    self?.phase = .ready
                    self?.isPlaying = true
                case .failed:
                    let message = item.error?.localizedDescription ?? "Playback error"
                    self?.phase = .failed(message)
                default:
                    break
                }
            }
        }

        player.replaceCurrentItem(with: item)
        player.rate = seekedToResume ? 0 : speed

        if resumeMs > 0 {
            player.seek(
                to: CMTime(seconds: Double(resumeMs) / 1000.0, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.seekedToResume = false
                    self?.player.play()
                    self?.player.rate = self?.speed ?? 1.0
                }
            }
        } else {
            player.play()
            player.rate = speed
        }

        loadSelectedSubtitle()
    }

    // MARK: Observers

    private func setupObservers() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.currentTime = time.seconds.isFinite ? time.seconds : 0
            let duration = self.player.currentItem?.duration.seconds ?? 0
            self.duration = (duration.isFinite && duration > 0) ? duration : 0
            self.isBuffering = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate

            // Periodic progress save every ~10 seconds (setViewPos).
            if abs(self.currentTime - self.lastSavedPosition) >= 10 {
                self.lastSavedPosition = self.currentTime
                self.saveProgress(force: false)
            }
        }

        rateObservation = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if player.rate > 0 {
                    self.isPlaying = true
                } else if self.player.timeControlStatus != .waitingToPlayAtSpecifiedRate {
                    self.isPlaying = false
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleVideoEnded()
        }

        progressSaveTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateCurrentCue()
        }
    }

    // MARK: Progress persistence (setViewPos / setLastWatched)

    private func saveProgress(force: Bool) {
        guard duration > 0, currentTime > 0 else { return }
        guard let resultUrl = config.resultUrl, let apiName = config.apiName else { return }

        if isSeries {
            let episode = config.episodes[currentEpisodeIndex]
            api.saveViewPos(
                parentId: Int32(episode.parentId),
                episodeId: Int32(episode.episodeId),
                positionMs: Int64(currentTime * 1000),
                durationMs: Int64(duration * 1000)
            )
            api.saveResumeProgress(
                name: config.resultName,
                url: resultUrl,
                apiName: apiName,
                typeInternalId: 3,
                posterUrl: config.posterUrl,
                parentId: Int32(episode.parentId),
                episode: Int32(episode.episode),
                season: Int32(episode.season),
                positionMs: Int64(currentTime * 1000),
                durationMs: Int64(duration * 1000)
            )
        } else {
            api.saveResumeProgress(
                name: config.resultName,
                url: resultUrl,
                apiName: apiName,
                typeInternalId: 1,
                posterUrl: config.posterUrl,
                parentId: Int32(api.parentIdFor(url: resultUrl, name: config.resultName)),
                episode: 0,
                season: 0,
                positionMs: Int64(currentTime * 1000),
                durationMs: Int64(duration * 1000)
            )
        }
    }

    private func handleVideoEnded() {
        saveProgress(force: true)

        if isSeries {
            let episode = config.episodes[currentEpisodeIndex]
            api.setEpisodeWatched(parentId: Int32(episode.parentId), episodeId: Int32(episode.episodeId), watched: true)
        }

        if api.settings.autoPlayNext && hasNextEpisode {
            playNextEpisode()
        }
    }

    // MARK: Controls

    func togglePlay() {
        if isPlaying {
            player.pause()
        } else {
            if currentTime >= duration - 0.5 && duration > 0 {
                seek(to: 0)
            }
            player.play()
            player.rate = speed
        }
        isPlaying.toggle()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async {
                self?.currentTime = clamped
            }
        }
    }

    func skip(by seconds: Double) {
        seek(to: currentTime + Double(Kotlin.shared.api.settings.seekTimeSeconds) * (seconds > 0 ? 1 : -1))
    }

    func setSpeed(_ newSpeed: Float) {
        speed = newSpeed
        api.settings.defaultPlaybackSpeed = newSpeed
        if isPlaying {
            player.rate = newSpeed
        }
    }

    func switchLink(_ index: Int) {
        guard index != currentLinkIndex, index < links.count else { return }
        let resumeAt = currentTime
        currentLinkIndex = index
        startPlaybackAfterSeek(resumeAt: resumeAt)
    }

    private func startPlaybackAfterSeek(resumeAt: Double) {
        guard currentLinkIndex < links.count else { return }
        let link = links[currentLinkIndex]
        var headers = link.headers
        if !link.referer.isEmpty {
            headers["Referer"] = link.referer
        }
        guard let url = Self.playbackURL(link.url) else { return }
        loadPlayerItem(url: url, headers: headers, referer: link.referer, resumeMs: Int64(resumeAt * 1000))
    }

    /// Stream URLs from extensions sometimes carry unescaped spaces or
    /// unicode: fall back to percent-encoding when strict parsing fails.
    private static func playbackURL(_ raw: String) -> URL? {
        if let url = URL(string: raw) { return url }
        return raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
            .flatMap { URL(string: $0) }
    }

    /// A movie's Continue-watching entry, matched by its result url.
    private func savedMoviePositionMs() -> Int64 {
        let cards = api.uiResumeCards()
        guard let card = cards.first(where: { $0.url == config.resultUrl }) else { return 0 }
        return card.positionMs
    }

    func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            controlsVisible.toggle()
        }
        if controlsVisible {
            scheduleControlsHide()
        }
    }

    private var hideTask: Task<Void, Never>?
    private func scheduleControlsHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isPlaying else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    self.controlsVisible = false
                }
            }
        }
    }

    // MARK: Episodes

    func playNextEpisode() {
        guard hasNextEpisode else { return }
        currentEpisodeIndex += 1
        seekedToResume = false
        resolveLinks()
    }

    func playPreviousEpisode() {
        guard hasPreviousEpisode else { return }
        currentEpisodeIndex -= 1
        seekedToResume = false
        resolveLinks()
    }

    func playEpisode(at index: Int) {
        guard index >= 0, index < config.episodes.count else { return }
        currentEpisodeIndex = index
        seekedToResume = false
        resolveLinks()
    }

    // MARK: Subtitles

    func selectSubtitle(_ subtitle: UISubtitle?) {
        selectedSubtitle = subtitle
        subtitlesCues = []
        currentCue = nil
        if let subtitle {
            let headers = currentLinkIndex < links.count ? links[currentLinkIndex].headers : [:]
            SubtitleParser.load(from: subtitle.url, headers: headers) { [weak self] cues in
                self?.subtitlesCues = cues
            }
        }
    }

    private func loadSelectedSubtitle() {
        if let selected = selectedSubtitle {
            selectSubtitle(selected)
        }
    }

    private func updateCurrentCue() {
        guard !subtitlesCues.isEmpty else { return }
        let time = currentTime
        let cue = subtitlesCues.first { $0.contains(time: time) }
        if cue != currentCue {
            currentCue = cue
        }
    }

    /// True during the first 85s of a long video — mirrors the Skip Intro UX.
    var showSkipIntro: Bool {
        currentTime > 5 && currentTime < 85 && duration > 300
    }

    func skipIntro() {
        seek(to: 85)
    }

    // MARK: Download

    func downloadCurrentSource() {
        guard currentLinkIndex < links.count else { return }
        let link = links[currentLinkIndex]
        var headers = link.headers
        if !link.referer.isEmpty {
            headers["Referer"] = link.referer
        }
        let name = isSeries
            ? "\(config.resultName) S\(config.episodes[currentEpisodeIndex].season)E\(config.episodes[currentEpisodeIndex].episode)"
            : config.resultName
        DownloadManager.shared.download(urlString: link.url, suggestedName: name, headers: headers)
    }
}
