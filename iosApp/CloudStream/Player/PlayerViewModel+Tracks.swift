import AVFoundation
import Foundation
import SwiftUI

/// One selectable video quality inside the current stream (an HLS/DASH
/// variant): "Auto" stays a UI-level row, the model only carries real ones.
struct TrackQuality: Identifiable, Equatable {
    let id: String
    let label: String
    let size: CGSize
    static let auto = TrackQuality(id: "auto", label: "Auto", size: .zero)
}

/// One selectable audio track inside the current stream.
struct TrackAudio: Identifiable, Equatable {
    let id: String
    let label: String
    let option: AVMediaSelectionOption?
}

/// Holds the in-stream track state for the player (requirement 6): the
/// qualities and audio tracks found inside the current video url, switched
/// without reloading the stream. All state is written from the main actor
/// (load() hops back to it before touching anything published).
final class PlayerTracksModel: ObservableObject {
    @Published var qualities: [TrackQuality] = []
    @Published var audios: [TrackAudio] = []
    @Published var selectedQualityId: String = TrackQuality.auto.id
    @Published var selectedAudioId: String?

    /// The Track button only appears when the url has more than one
    /// quality or more than one audio track.
    var hasMultipleTracks: Bool { qualities.count > 1 || audios.count > 1 }

    var audioRowTitle: String {
        audios.first { $0.id == selectedAudioId }?.label ?? "Audio"
    }

    var qualityRowTitle: String {
        if selectedQualityId == TrackQuality.auto.id { return "Quality" }
        return qualities.first { $0.id == selectedQualityId }?.label ?? "Quality"
    }

    fileprivate var audibleGroup: AVMediaSelectionGroup?
    private weak var player: AVPlayer?

    func load(from player: AVPlayer) {
        self.player = player
        guard let item = player.currentItem, let asset = item.asset as? AVURLAsset else { return }

        Task { [weak self] in
            // Audio tracks (multiple AAC/AC3 languages inside one stream).
            // Only the async AVAsset loads run off-main; every AVPlayerItem
            // access happens on the main actor below.
            if let group = try? await asset.loadMediaSelectionGroup(for: .audible) {
                let options = group.options
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    // Deprecated since iOS 15 but still the reliable way to
                    // read which option is playing right now.
                    let current = item.selectedMediaOption(in: group)
                    self.audibleGroup = options.count > 1 ? group : nil
                    self.audios = options.map { option in
                        TrackAudio(id: self.audioId(for: option), label: option.displayName, option: option)
                    }
                    self.selectedAudioId = current.map { self.audioId(for: $0) }
                }
            } else {
                await MainActor.run { [weak self] in
                    self?.audios = []
                    self?.audibleGroup = nil
                    self?.selectedAudioId = nil
                }
            }

            // Quality variants of an HLS master playlist (1080p / 720p / …).
            let variants = (try? await asset.load(.variants)) ?? []
            let mapped: [TrackQuality] = variants.compactMap { variant in
                guard let attributes = variant.videoAttributes else { return nil }
                let size = attributes.presentationSize
                guard size.height > 1 else { return nil }
                let height = Int(size.height.rounded())
                return TrackQuality(id: String(height), label: "\(height)p", size: size)
            }
            let unique = Dictionary(grouping: mapped, by: \.id)
                .compactMap { _, group -> TrackQuality? in group.first }
                .sorted { $0.size.height > $1.size.height }
            await MainActor.run { [weak self] in
                self?.qualities = unique
                self?.selectedQualityId = TrackQuality.auto.id
            }
        }
    }

    private func audioId(for option: AVMediaSelectionOption) -> String {
        String(describing: ObjectIdentifier(option).hashValue)
    }

    /// Pins playback to a variant at or below `size` (AVPlayer picks the
    /// best match); `.zero` returns to adaptive Auto.
    func selectQuality(_ quality: TrackQuality) {
        selectedQualityId = quality.id
        player?.currentItem?.preferredMaximumResolution = quality.size
    }

    func selectAudio(_ audio: TrackAudio) {
        guard let group = audibleGroup, let option = audio.option, let player else { return }
        player.currentItem?.select(option, in: group)
        selectedAudioId = audio.id
    }
}

extension PlayerViewModel {
    /// Reloads quality/audio tracks for the current item; called when the
    /// item becomes ready to play. Hops to the main actor because the status
    /// observer runs on a plain dispatch queue.
    func refreshTracks() {
        let player = self.player
        let tracks = self.tracks
        Task { @MainActor in
            tracks.load(from: player)
        }
    }
}
