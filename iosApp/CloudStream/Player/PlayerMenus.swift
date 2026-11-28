import SwiftUI
import Shared

/// The player's picker sheets (Sources, Speed, Subtitles, Episodes): a
/// scrollable card in the style of CloudStream Android's picker, with a
/// checkmark on the selected row. Split out of PlayerView to keep files small.
extension PlayerView {
    @ViewBuilder
    func playerSelectionSheet(kind: PlayerMenuKind) -> some View {
        switch kind {
        case .sources:
            PlayerSelectionSheet(title: "Sources", onClose: { activeMenu = nil }) {
                sourcesRows
            }
        case .speed:
            PlayerSelectionSheet(title: "Speed", onClose: { activeMenu = nil }) {
                speedRows
            }
        case .subtitles:
            PlayerSelectionSheet(title: "Subtitles", onClose: { activeMenu = nil }) {
                subtitleRows
            }
        case .episodes:
            PlayerSelectionSheet(title: "Episodes", onClose: { activeMenu = nil }) {
                episodeRows
            }
        }
    }

    // MARK: Rows

    var sourcesRows: some View {
        ForEach(Array(viewModel.links.enumerated()), id: \.offset) { index, link in
            PlayerMenuRow(label: link.qualityLabel, selected: index == viewModel.currentLinkIndex) {
                viewModel.switchLink(index)
                activeMenu = nil
            }
        }
    }

    var speedRows: some View {
        ForEach(PlayerViewModel.speedPresets, id: \.self) { value in
            PlayerMenuRow(
                label: "\(String(format: "%.2f", value))x",
                selected: String(format: "%.2f", value) == String(format: "%.2f", viewModel.speed)
            ) {
                viewModel.setSpeed(value)
                activeMenu = nil
            }
        }
    }

    var subtitleRows: some View {
        ForEach(Array(subtitleEntries.enumerated()), id: \.offset) { _, entry in
            PlayerMenuRow(label: entry.label, selected: entry.selected) {
                viewModel.selectSubtitle(entry.subtitle)
                activeMenu = nil
            }
        }
    }

    private var subtitleEntries: [(label: String, selected: Bool, subtitle: UISubtitle?)] {
        var entries: [(label: String, selected: Bool, subtitle: UISubtitle?)] = [
            ("No Subtitles", viewModel.selectedSubtitle == nil, nil)
        ]
        entries.append(contentsOf: viewModel.subtitles.map { sub in
            (sub.lang, viewModel.selectedSubtitle?.id == sub.id, Optional(sub))
        })
        return entries
    }

    /// Episodes sorted season-first then by number (1, 2, 3, …) regardless
    /// of the order the provider returned.
    private var sortedEpisodes: [(index: Int, episode: UIEpisode)] {
        viewModel.config.episodes.enumerated()
            .sorted { a, b in
                if a.element.season != b.element.season {
                    return a.element.season < b.element.season
                }
                if a.element.episode != b.element.episode {
                    return a.element.episode < b.element.episode
                }
                return a.offset < b.offset
            }
            .map { (index: $0.offset, episode: $0.element) }
    }

    var episodeRows: some View {
        ForEach(Array(sortedEpisodes.enumerated()), id: \.offset) { _, entry in
            let episode = entry.episode
            let suffix = episode.name.isEmpty ? "" : " · \(episode.name)"
            PlayerMenuRow(
                label: "Episode \(episode.episode)" + suffix,
                selected: entry.index == viewModel.currentEpisodeIndex
            ) {
                viewModel.playEpisode(at: entry.index)
                activeMenu = nil
            }
        }
    }
}

/// Bottom card with a scrollable, checkmarked list — the CloudStream picker.
struct PlayerSelectionSheet<Content: View>: View {
    let title: String
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)

            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider().overlay(Color.white.opacity(0.15))

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content()
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxHeight: max(180, UIScreen.main.bounds.height * 0.55))
            .background(Color(white: 0.13).ignoresSafeArea(edges: .bottom))
        }
    }
}

/// One selectable row: a leading checkmark marks the active choice.
struct PlayerMenuRow: View {
    let label: String
    let selected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 20)
                Text(label)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundColor(selected ? .white : .white.opacity(0.78))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
