import SwiftUI
import Shared

/// The player's control overlays: top bar (title, PiP), center transport
/// controls and the bottom bar with the picker pills. Split out of
/// PlayerView to keep files small.
extension PlayerView {
    var controlsOverlay: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            transportControls
            Spacer()
            bottomBar
        }
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.35).ignoresSafeArea())
        .onAppear {
            viewModel.scheduleControlsHide()
        }
    }

    var topBar: some View {
        HStack(spacing: 14) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.config.resultName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if !viewModel.episodeTitle.isEmpty {
                    Text(viewModel.episodeTitle)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }

            Spacer()

            if let pip = pipController, pip.isPictureInPicturePossible {
                Button {
                    pip.startPictureInPicture()
                    dismiss()
                } label: {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    var transportControls: some View {
        HStack(spacing: 34) {
            if viewModel.isSeries {
                Button {
                    viewModel.playPreviousEpisode()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 20))
                        .foregroundColor(viewModel.hasPreviousEpisode ? .white : .gray)
                }
                .disabled(!viewModel.hasPreviousEpisode)
            }

            Button {
                viewModel.skip(by: -1)
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            Button {
                viewModel.togglePlay()
            } label: {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.white)
            }

            Button {
                viewModel.skip(by: 1)
            } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 26))
                    .foregroundColor(.white)
            }

            if viewModel.isSeries {
                Button {
                    viewModel.playNextEpisode()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 20))
                        .foregroundColor(viewModel.hasNextEpisode ? .white : .gray)
                }
                .disabled(!viewModel.hasNextEpisode)
            }
        }
    }

    var bottomBar: some View {
        VStack(spacing: 8) {
            HStack {
                Text(timeString(viewModel.currentTime))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                Text("-" + timeString(max(0, viewModel.duration - viewModel.currentTime)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
            }

            Slider(
                value: Binding(
                    get: { viewModel.currentTime },
                    set: { newValue in
                        viewModel.seek(to: newValue)
                    }
                ),
                in: 0...max(0.1, viewModel.duration)
            )
            .accentColor(theme.scheme.accent)

            HStack(spacing: 12) {
                pillButton(icon: "list.bullet", text: "Source") {
                    activeMenu = .sources
                }

                pillButton(icon: "speedometer", text: "\(String(format: "%.2f", viewModel.speed))x") {
                    activeMenu = .speed
                }

                pillButton(icon: "captions.bubble", text: viewModel.selectedSubtitle?.lang ?? "Subtitles") {
                    activeMenu = .subtitles
                }

                // Tracks: in-stream quality and audio — only when the url
                // actually carries more than one of either.
                if tracks.hasMultipleTracks {
                    pillButton(
                        icon: "square.stack.3d.up",
                        text: tracks.selectedQualityId == TrackQuality.auto.id
                            ? "Tracks"
                            : tracks.qualityRowTitle
                    ) {
                        showTrackMenu = true
                    }
                }

                if viewModel.isSeries {
                    pillButton(icon: "rectangle.stack", text: "Episodes") {
                        activeMenu = .episodes
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func pillButton(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.14))
            .clipShape(Capsule())
        }
    }
}
