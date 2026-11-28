import SwiftUI

// Seasons block: a "Seasons" header with horizontally scrolling season text
// chips (specials last), then the selected season's episode cards. Two card
// styles exist — wide horizontal cards that slide in a row, and compact
// list rows. Season changes slide the cards in the direction of travel.

struct DetailSeriesContent: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails
    @Binding var selectedSeason: Int
    let watchedEpisodes: Set<String>
    let progressByEpisode: [String: DetailsViewModel.ProgressEntry]
    var onEpisodeClick: (MetaVideo) -> Void
    var onEpisodeLongPress: ((MetaVideo) -> Void)?
    var onSeasonLongPress: ((Int) -> Void)?

    var body: some View {
        let grouped = meta.groupedEpisodes
        if grouped.isEmpty {
            DetailSection(title: "Episodes") {
                Text("No episode list was published for this title.")
                    .font(.system(size: 14))
                    .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                if grouped.count > 1 {
                    seasonSelector(grouped)
                }
                SeasonEpisodesPager(
                    seasons: meta.sortedSeasons,
                    selectedSeason: $selectedSeason,
                    content: { season in
                        seasonContent(grouped[season] ?? [], seasonCount: grouped.count, season: season)
                    }
                )
            }
        }
    }

    // MARK: Season selector

    @ViewBuilder
    private func seasonSelector(_ grouped: [Int: [MetaVideo]]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Seasons")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(DetailPalette.onBackground(theme.scheme))

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(meta.sortedSeasons, id: \.self) { season in
                        SeasonChip(
                            label: meta.seasonLabel(season),
                            isSelected: season == selectedSeason,
                            onClick: {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    selectedSeason = season
                                }
                            },
                            onLongPress: {
                                onSeasonLongPress?(season)
                            }
                        )
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    // MARK: Season content

    @ViewBuilder
    private func seasonContent(_ episodes: [MetaVideo], seasonCount: Int, season: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if seasonCount == 1 {
                DetailSectionTitle(title: meta.seasonLabel(season))
            }
            EpisodeHorizontalRow(
                episodes: episodes,
                fallbackImage: meta.background ?? meta.poster,
                watchedEpisodes: watchedEpisodes,
                progressByEpisode: progressByEpisode,
                onEpisodeClick: onEpisodeClick,
                onEpisodeLongPress: onEpisodeLongPress
            )
        }
    }
}

/// One season chip in the selector row.
private struct SeasonChip: View {
    @EnvironmentObject var theme: ThemeManager
    let label: String
    let isSelected: Bool
    let onClick: () -> Void
    var onLongPress: (() -> Void)? = nil

    var body: some View {
        Button(action: onClick) {
            Text(label)
                .font(.system(size: 15, weight: isSelected ? .bold : .semibold))
                .foregroundColor(isSelected
                    ? DetailPalette.onBackground(theme.scheme)
                    : DetailPalette.onSurfaceVariant(theme.scheme))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(isSelected
            ? DetailPalette.surfaceVariant(theme.scheme).opacity(0.6)
            : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPress?()
            }
        )
        .accessibilityLabel(label)
    }
}

// Sliding pager: swaps the season's episode list with a directional slide,
// fading the outgoing one out faster than the incoming one fades in.
private struct SeasonEpisodesPager<Content: View>: View {
    let seasons: [Int]
    @Binding var selectedSeason: Int
    @ViewBuilder let content: (Int) -> Content

    @State private var lastSeason: Int

    init(seasons: [Int], selectedSeason: Binding<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
        self.seasons = seasons
        self._selectedSeason = selectedSeason
        self.content = content
        self.lastSeason = selectedSeason.wrappedValue
    }

    private var slideDirection: Edge {
        guard
            let fromIndex = seasons.firstIndex(of: lastSeason),
            let toIndex = seasons.firstIndex(of: selectedSeason)
        else { return .trailing }
        return toIndex >= fromIndex ? .trailing : .leading
    }

    var body: some View {
        content(selectedSeason)
            .id(selectedSeason)
            .transition(.asymmetric(
                insertion: .move(edge: slideDirection).combined(with: .opacity),
                removal: .move(edge: slideDirection == .trailing ? .leading : .trailing)
                    .combined(with: .opacity)
            ))
            .animation(.easeInOut(duration: 0.22), value: selectedSeason)
            .onChange(of: selectedSeason) { newValue in
                lastSeason = newValue
            }
    }
}

// MARK: - Horizontal episode cards

/// The phone-metric card block: 296x184 cards, 12pt gaps.
private struct EpisodeCardMetrics {
    let itemSpacing: CGFloat = 12
    let cardWidth: CGFloat = 296
    let cardHeight: CGFloat = 184
    let cornerRadius: CGFloat = 10
    let contentPadding: CGFloat = 10
    let titleSize: CGFloat = 14
    let titleLineHeight: CGFloat = 19
    let bodySize: CGFloat = 11
    let bodyLineHeight: CGFloat = 15
    let overviewMaxLines = 2
    let metaSize: CGFloat = 10
    let badgeSize: CGFloat = 9
    let badgeRadius: CGFloat = 5
    let badgeHPadding: CGFloat = 7
    let badgeVPadding: CGFloat = 3
}

private struct EpisodeHorizontalRow: View {
    let episodes: [MetaVideo]
    let fallbackImage: String?
    let watchedEpisodes: Set<String>
    let progressByEpisode: [String: DetailsViewModel.ProgressEntry]
    let onEpisodeClick: (MetaVideo) -> Void
    let onEpisodeLongPress: ((MetaVideo) -> Void)?

    private let metrics = EpisodeCardMetrics()

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: metrics.itemSpacing) {
                ForEach(episodes) { episode in
                    EpisodeHorizontalCard(
                        episode: episode,
                        fallbackImage: fallbackImage,
                        isWatched: watchedEpisodes.contains(episode.id),
                        progress: progressByEpisode[episode.id],
                        metrics: metrics,
                        onClick: { onEpisodeClick(episode) },
                        onLongPress: { onEpisodeLongPress?(episode) }
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 2)
        }
    }
}

/// Wide image card with a bottom gradient holding the episode code pill,
/// title, overview and a runtime/rating/date meta line; a watched badge
/// tops the corner and a thin progress bar sits at the bottom edge.
private struct EpisodeHorizontalCard: View {
    @EnvironmentObject var theme: ThemeManager
    let episode: MetaVideo
    let fallbackImage: String?
    let isWatched: Bool
    let progress: DetailsViewModel.ProgressEntry?
    let metrics: EpisodeCardMetrics
    let onClick: () -> Void
    let onLongPress: (() -> Void)?

    var body: some View {
        Button(action: onClick) {
            ZStack(alignment: .bottomLeading) {
                artwork
                bottomShade

                VStack(alignment: .leading, spacing: 6) {
                    EpisodeCodeBadge(
                        text: episode.episodeBadge,
                        textSize: metrics.badgeSize,
                        radius: metrics.badgeRadius,
                        hPadding: metrics.badgeHPadding,
                        vPadding: metrics.badgeVPadding,
                        backgroundAlpha: 0.42
                    )

                    Text(episode.title)
                        .font(.system(size: metrics.titleSize, weight: .heavy))
                        .lineSpacing(max(0, metrics.titleLineHeight - metrics.titleSize))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let overview = episode.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.system(size: metrics.bodySize))
                            .lineSpacing(max(0, metrics.bodyLineHeight - metrics.bodySize))
                            .foregroundColor(.white.opacity(0.86))
                            .lineLimit(metrics.overviewMaxLines)
                            .multilineTextAlignment(.leading)
                    }

                    metaLine
                }
                .padding(.all, metrics.contentPadding)
                .padding(.bottom, 12 + progressBarBottomSpace)

                watchedBadge
                availabilityBadge
                progressBar
            }
            .frame(width: metrics.cardWidth, height: metrics.cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.cornerRadius)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onLongPress?()
            }
        )
    }

    private var progressBarBottomSpace: CGFloat {
        (progress?.isCompleted == false && (progress?.durationMs ?? 0) > 0) ? 14 : 0
    }

    private var artwork: some View {
        AsyncPosterImage(url: episode.thumbnail ?? fallbackImage)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // Gradient matching the card overlay: clear through the middle, deep
    // black under the text block.
    private var bottomShade: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: 0.42),
                .init(color: .black.opacity(0.20), location: 0.56),
                .init(color: .black.opacity(0.45), location: 0.70),
                .init(color: .black.opacity(0.68), location: 0.84),
                .init(color: .black.opacity(0.92), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var watchedBadge: some View {
        VStack {
            HStack {
                Spacer()
                if isWatched {
                    WatchedBadge()
                        .padding(metrics.contentPadding)
                }
            }
            Spacer()
        }
    }

    private var availabilityBadge: some View {
        VStack {
            HStack {
                if !isWatched {
                    EpisodeAvailabilityBadge(
                        releasedMs: episode.releasedMs,
                        available: episode.available
                    )
                    .padding(metrics.contentPadding)
                }
                Spacer()
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var metaLine: some View {
        let runtime = DetailsFormat.runtime(fromMinutes: episode.runTimeMinutes)
        let rating = DetailsFormat.scoreLabel(episode.rating)
        let date = DetailsFormat.airDate(episode.releasedMs)
        if runtime != nil || rating != nil || date != nil {
            HStack(spacing: 12) {
                if let runtime {
                    Text(runtime)
                        .font(.system(size: metrics.metaSize))
                        .foregroundColor(.white.opacity(0.78))
                        .lineLimit(1)
                }
                if let rating {
                    HStack(spacing: 4) {
                        Text("IMDb")
                            .font(.system(size: metrics.metaSize, weight: .semibold))
                            .foregroundColor(.white.opacity(0.78))
                        Text(rating)
                            .font(.system(size: metrics.metaSize, weight: .semibold))
                            .foregroundColor(DetailPalette.ratingYellow)
                    }
                }
                Spacer(minLength: 0)
                if let date {
                    Text(date)
                        .font(.system(size: metrics.metaSize))
                        .foregroundColor(.white.opacity(0.78))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    @ViewBuilder
    private var progressBar: some View {
        if let progress, progress.durationMs > 0, !progress.isCompleted {
            VStack {
                Spacer()
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(theme.scheme.accent)
                            .frame(width: geo.size.width * CGFloat(progress.fraction))
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, metrics.contentPadding)
                .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Solid episode code pill, e.g. "S1:E2".
struct EpisodeCodeBadge: View {
    let text: String
    let textSize: CGFloat
    let radius: CGFloat
    let hPadding: CGFloat
    let vPadding: CGFloat
    let backgroundAlpha: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: textSize, weight: .semibold))
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, hPadding)
            .padding(.vertical, vPadding)
            .background(Color.black.opacity(backgroundAlpha))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .lineLimit(1)
            .accessibilityLabel(text)
    }
}

/// Animated checkmark circle shown on watched episodes.
struct WatchedBadge: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: 28, height: 28)
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
        }
        .transition(.scale.combined(with: .opacity))
    }
}
