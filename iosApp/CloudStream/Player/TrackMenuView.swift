import SwiftUI
import AVFoundation

/// Full-screen track picker (requirement 11): quality variants on one side,
/// audio tracks on the other, checkmark on the active choice in each.
struct TrackMenuView: View {
    @ObservedObject var tracks: PlayerTracksModel
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)

            VStack(spacing: 0) {
                HStack {
                    Text("Tracks")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

                HStack(alignment: .top, spacing: 0) {
                    TrackColumn(title: "Quality") {
                        qualityRows
                    }

                    Divider()
                        .overlay(Color.white.opacity(0.14))

                    TrackColumn(title: "Audio") {
                        audioRows
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private var qualityRows: some View {
        TrackMenuRow(label: TrackQuality.auto.label, selected: tracks.selectedQualityId == TrackQuality.auto.id) {
            tracks.selectQuality(.auto)
        }
        ForEach(tracks.qualities) { quality in
            TrackMenuRow(label: quality.label, selected: tracks.selectedQualityId == quality.id) {
                tracks.selectQuality(quality)
            }
        }
        if tracks.qualities.isEmpty {
            TrackMenuRow(label: "Auto", selected: tracks.selectedQualityId == TrackQuality.auto.id) {
                tracks.selectQuality(.auto)
            }
        }
    }

    @ViewBuilder
    private var audioRows: some View {
        ForEach(tracks.audios) { audio in
            TrackMenuRow(label: audio.label, selected: tracks.selectedAudioId == audio.id) {
                tracks.selectAudio(audio)
            }
        }
        if tracks.audios.isEmpty {
            Text("No separate audio tracks")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.55))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
    }
}

/// One scrollable half of the full-screen track menu.
private struct TrackColumn<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.6))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One selectable track row with a leading checkmark.
private struct TrackMenuRow: View {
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
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
