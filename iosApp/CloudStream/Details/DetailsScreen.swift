import SwiftUI
import Shared

// The details screen: a cinematic hero followed by the action row, metadata
// block, cast, seasons and recommendations, with a floating header that
// fades in as the hero scrolls away. Loading and failure states reuse the
// app's shared screens.

/// Posted whenever a title's library state changes; home and library
/// screens refresh their shelves on it.
extension Notification.Name {
    static let libraryChanged = Notification.Name("library_changed")
}

struct DetailsScreen: View {
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.presentationMode) private var presentationMode
    @StateObject private var viewModel: DetailsViewModel
    @State private var scrollOffset: CGFloat = 0
    @State private var topInset: CGFloat = 0
    @State private var playerConfig: PlayerConfig?
    @State private var longPressedEpisode: MetaVideo?
    @State private var longPressedSeason: Int?
    @State private var shuffleActive = false

    init(url: String, apiName: String, prefillTitle: String? = nil) {
        _viewModel = StateObject(wrappedValue: DetailsViewModel(url: url, apiName: apiName, prefillTitle: prefillTitle))
    }

    var body: some View {
        ZStack(alignment: .top) {
            content
            if case .loaded = viewModel.state, let meta = viewModel.meta {
                DetailFloatingHeader(
                    meta: meta,
                    isSaved: viewModel.isBookmarked,
                    progress: headerProgress,
                    topInset: topInset,
                    onToggleSaved: { viewModel.toggleBookmark() }
                )
            }
            // The back control stays visible over the hero at all times and
            // lines up with the floating header's reserved slot, so the
            // button never moves while the header fades in beneath it.
            DetailBackButton(
                inset: topInset,
                onBack: { presentationMode.wrappedValue.dismiss() }
            )
        }
        // The details screen is a full-bleed cinematic page: the tab bar and
        // the system navigation bar are hidden while it is pushed.
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.hidden, for: .navigationBar)
        .background(theme.scheme.blackBackground.ignoresSafeArea())
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: DetailsTopInsetKey.self, value: geo.safeAreaInsets.top)
            }
        )
        .background(InteractivePopEnabler())
        .onPreferenceChange(DetailsTopInsetKey.self) { topInset = $0 }
        .onAppear {
            if case .loading = viewModel.state {
                viewModel.load()
            }
        }
        // Season picks persist so the screen reopens on the same season.
        .onChange(of: viewModel.selectedSeason) { newSeason in
            viewModel.selectSeason(newSeason)
        }
        .fullScreenCover(item: $playerConfig) { config in
            PlayerView(config: config)
                .onDisappear {
                    viewModel.refreshWatchData()
                }
        }
        .confirmationDialog(
            episodeDialogTitle,
            isPresented: Binding(
                get: { longPressedEpisode != nil },
                set: { if !$0 { longPressedEpisode = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let episode = longPressedEpisode {
                Button(viewModel.isEpisodeWatched(episode) ? "Mark as unwatched" : "Mark as watched") {
                    viewModel.markEpisodeWatched(episode, watched: !viewModel.isEpisodeWatched(episode))
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            seasonDialogTitle,
            isPresented: Binding(
                get: { longPressedSeason != nil },
                set: { if !$0 { longPressedSeason = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let season = longPressedSeason {
                Button("Mark season as watched") {
                    viewModel.markSeasonWatched(season, watched: true)
                }
                Button("Mark season as unwatched") {
                    viewModel.markSeasonWatched(season, watched: false)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var episodeDialogTitle: String {
        longPressedEpisode.map { viewModel.isEpisodeWatched($0) ? "Episode watched" : "Episode" } ?? "Episode"
    }

    private var seasonDialogTitle: String {
        longPressedSeason.map { viewModel.meta?.seasonLabel($0) ?? "Season" } ?? "Season"
    }

    // Header starts fading in once the hero's bottom edge nears the top.
    // The tracked offset is the content's minY, so scrolling up yields a
    // negative value; the scrolled distance is its absolute value.
    private var headerProgress: CGFloat {
        guard let meta = viewModel.meta else { return 0 }
        let hero = DetailHero(meta: meta, scrollOffset: scrollOffset).heroHeight
        let scrolled = max(0, -scrollOffset)
        let start = hero - 120
        let span: CGFloat = 120
        return min(max((scrolled - start) / span, 0), 1)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            LoadingView(text: "Loading...")
        case .failed(let message):
            ErrorStateView(message: message) {
                viewModel.load()
            }
        case .loaded:
            if let meta = viewModel.meta {
                loadedContent(meta)
            } else {
                LoadingView(text: "Loading...")
            }
        }
    }

    // MARK: Loaded layout

    private func loadedContent(_ meta: MetaDetails) -> some View {
        OffsetTrackingScrollView(onScroll: { offset in
            scrollOffset = offset
        }) {
            VStack(alignment: .leading, spacing: 24) {
                DetailHero(meta: meta, scrollOffset: scrollOffset)

                DetailActions(
                    playLabel: playButtonLabel,
                    isSaved: viewModel.isBookmarked,
                    isWatched: viewModel.isWatched,
                    shuffleActive: shuffleActive,
                    onPlayClick: {
                        if shuffleActive, let random = viewModel.shuffledEpisode() {
                            play(random)
                        } else {
                            play(viewModel.defaultEpisode())
                        }
                    },
                    onShuffleClick: meta.isSeries ? { shuffleActive.toggle() } : nil,
                    onWatchedClick: { viewModel.toggleWatched() },
                    onSaveClick: { viewModel.toggleBookmark() },
                    onSaveLongClick: nil
                )

                DetailMetaInfo(meta: meta)

                if !meta.cast.isEmpty {
                    DetailCastSection(cast: meta.cast)
                }

                if meta.isSeries || !meta.videos.isEmpty {
                    DetailSeriesContent(
                        meta: meta,
                        selectedSeason: $viewModel.selectedSeason,
                        watchedEpisodes: viewModel.watchedEpisodes,
                        progressByEpisode: viewModel.progressByEpisode,
                        onEpisodeClick: { play($0) },
                        onEpisodeLongPress: { longPressedEpisode = $0 },
                        onSeasonLongPress: { longPressedSeason = $0 }
                    )
                }

                DetailAdditionalInfoSection(meta: meta)

                DetailPosterRailSection(title: "More like this", items: meta.moreLikeThis)

                Color.clear.frame(height: 32)
            }
            .background(theme.scheme.blackBackground)
        }
        // The artwork bleeds under the status bar like the hero design.
        .ignoresSafeArea(edges: .top)
    }

    private var playButtonLabel: String {
        guard let meta = viewModel.meta else { return "Play" }
        guard meta.isSeries, let episode = viewModel.defaultEpisode() else { return "Play" }
        let progress = viewModel.progress(for: episode)
        let resuming = (progress?.positionMs ?? 0) > 0
        let code = episode.episode.map { "E\(String($0))" } ?? ""
        return resuming ? "Resume \(code)" : "Play \(code)"
    }

    // MARK: Playback

    private func play(_ episode: MetaVideo?) {
        guard let meta = viewModel.meta else { return }

        var resume: Int64 = 0
        if let episode {
            resume = viewModel.resumePosition(for: episode)
        }

        // Extension providers resolve links with a data string: the
        // episode's data, the movie's dataUrl, or as a last resort the page
        // url. Built-in providers resolve through the shared API instead.
        let extensionData: String?
        if viewModel.isExtensionResult {
            extensionData = viewModel.playbackData(for: episode) ?? viewModel.url
        } else {
            extensionData = nil
        }

        let parentId = viewModel.parentIdForPlayer
        let uiEpisodes = meta.videos.map { video in
            UIEpisode(
                data: video.data,
                name: video.title,
                season: MetaDetails.normalizeSeason(video.season),
                episode: video.episode ?? (video.index + 1),
                posterUrl: video.thumbnail,
                index: video.index,
                watched: viewModel.isEpisodeWatched(video),
                progressPercent: Int((viewModel.progressByEpisode[video.id]?.fraction ?? 0) * 100),
                episodeId: viewModel.episodeIdForPlayer(video),
                parentId: parentId
            )
        }

        let startIndex = episode.flatMap { current in
            uiEpisodes.firstIndex(where: { $0.id == current.id })
        } ?? 0

        playerConfig = PlayerConfig(
            resultUrl: viewModel.url,
            apiName: meta.providerApiName,
            resultName: meta.name,
            posterUrl: meta.poster,
            backdropUrl: meta.background,
            logoUrl: meta.logo,
            episodes: meta.isSeries ? uiEpisodes : [],
            startIndex: startIndex,
            resumePositionMs: resume,
            directUrl: nil,
            extensionData: extensionData
        )
    }
}

// MARK: - Additional info rows

/// "Movie details" / "Show details": label-value rows with hairline
/// dividers, only the facts the source actually provides.
private struct DetailAdditionalInfoSection: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails

    private var rows: [(label: String, value: String)] {
        var list: [(label: String, value: String)] = []
        if let release = meta.releaseInfo {
            list.append(("Release info", release))
        }
        if let runtime = DetailsFormat.runtime(fromMinutes: meta.runtimeMinutes) {
            list.append(("Runtime", runtime))
        }
        if let age = meta.ageRating, !age.isEmpty {
            list.append(("Certification", age))
        }
        return list
    }

    var body: some View {
        if !rows.isEmpty {
            DetailSection(
                title: meta.isSeries ? "Show details" : "Movie details",
                showHeader: true
            ) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        VStack(spacing: 0) {
                            infoRow(label: row.label, value: row.value)
                            if index < rows.count - 1 {
                                Rectangle()
                                    .fill(DetailPalette.onBackground(theme.scheme).opacity(0.10))
                                    .frame(height: 1)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(DetailPalette.onBackground(theme.scheme).opacity(0.8))
            Spacer(minLength: 16)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(DetailPalette.onBackground(theme.scheme))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Back control and pop gesture

/// The always-visible back button pinned to the top-leading corner. Its 40pt
/// hit area and 24pt chevron match the floating header's reserved slot, so
/// the two line up pixel for pixel while the header fades in.
private struct DetailBackButton: View {
    let inset: CGFloat
    let onBack: () -> Void

    var body: some View {
        VStack {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 1)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("Back")
                Spacer()
            }
            Spacer()
        }
        .padding(.top, max(inset - 6, inset * 0.8))
        .padding(.leading, 16)
    }
}

/// Restores the interactive back swipe: a hidden navigation bar makes UIKit's
/// default pop-gesture delegate block the edge swipe, so the delegate is
/// cleared and the gesture re-enabled on the enclosing navigation controller.
private struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        DispatchQueue.main.async {
            var node: UIViewController? = controller
            while let current = node {
                if let navigation = current as? UINavigationController {
                    if let gesture = navigation.interactivePopGestureRecognizer {
                        gesture.delegate = nil
                        gesture.isEnabled = true
                    }
                    break
                }
                node = current.parent
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

// MARK: - Scroll offset tracking

/// A ScrollView whose content reports its vertical offset relative to the
/// container's top (negative while pulled down, positive while scrolled).
private struct OffsetTrackingScrollView<Content: View>: View {
    let onScroll: (CGFloat) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            content()
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: DetailsScrollOffsetKey.self,
                            value: geo.frame(in: .named("detailsScroll")).minY
                        )
                    }
                )
        }
        .coordinateSpace(name: "detailsScroll")
        .onPreferenceChange(DetailsScrollOffsetKey.self, perform: onScroll)
    }
}

private struct DetailsScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Reports the window's top safe-area inset so the floating header can
/// cover the status bar.
private struct DetailsTopInsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
