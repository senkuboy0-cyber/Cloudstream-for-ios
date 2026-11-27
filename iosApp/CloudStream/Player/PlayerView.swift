import AVFoundation
import AVKit
import SwiftUI
import UIKit
import Shared

/// AVPlayer layer host (equivalent of the PlayerView in the Android app).
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

/// Full screen player — port of FullScreenPlayer/GeneratorPlayer UI:
/// top bar, center transport controls, seek bar, source/speed/subtitle/
/// episode pickers, skip intro, download and PiP.
struct PlayerView: View {
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: PlayerViewModel
    @State private var pipController: AVPictureInPictureController?
    @State private var showDownloadToast = false

    init(config: PlayerConfig) {
        _viewModel = StateObject(wrappedValue: PlayerViewModel(config: config))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: viewModel.player)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.toggleControls()
                }
                .onDoubleTapGesture { location in
                    // Double tap left/right seeks (ExoPlayer behaviour).
                    let screenWidth = UIScreen.main.bounds.width
                    if location.x < screenWidth / 2 {
                        viewModel.skip(by: -1)
                    } else {
                        viewModel.skip(by: 1)
                    }
                }

            if viewModel.phase == .buffering || viewModel.phase == .loadingLinks {
                LoadingView(text: viewModel.phase == .loadingLinks ? "Loading sources..." : "Buffering...")
                    .environment(\.colorScheme, .dark)
                    .background(Color.black.opacity(0.4).ignoresSafeArea())
            }

            if case .failed(let message) = viewModel.phase {
                errorOverlay(message)
            }

            if viewModel.controlsVisible {
                controlsOverlay
            }

            subtitleOverlay

            if viewModel.showSkipIntro && viewModel.controlsVisible == false {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            viewModel.skipIntro()
                        } label: {
                            Text("Skip Intro")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.85))
                                .foregroundColor(.black)
                                .clipShape(Capsule())
                        }
                        .padding(20)
                    }
                }
            }

            if showDownloadToast {
                VStack {
                    Spacer()
                    Text("Download started — see Downloads tab")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.8))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .padding(.bottom, 90)
                }
            }
        }
        .onAppear {
            viewModel.start()
            requestLandscape(true)
            if #available(iOS 15.0, *) {
                pipController = AVPictureInPictureController(playerLayer: PlayerLayerHost.layer(for: viewModel.player))
            }
        }
        .onDisappear {
            requestLandscape(false)
        }
        .persistentSystemOverlays(.hidden)
    }

    // MARK: Controls

    private var controlsOverlay: some View {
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
            // Auto-hide handled in the view model.
        }
    }

    private var topBar: some View {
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

    private var transportControls: some View {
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

    private var bottomBar: some View {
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

            HStack(spacing: 14) {
                // Source / mirror picker
                Menu {
                    ForEach(Array(viewModel.links.enumerated()), id: \.offset) { index, link in
                        Button(link.qualityLabel) {
                            viewModel.switchLink(index)
                        }
                    }
                } label: {
                    pillLabel(icon: "list.bullet", text: "Source")
                }

                // Speed
                Menu {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                        Button("\(String(format: "%.2f", value))x") {
                            viewModel.setSpeed(Float(value))
                        }
                    }
                } label: {
                    pillLabel(icon: "speedometer", text: "\(String(format: "%.2f", viewModel.speed))x")
                }

                // Subtitles
                Menu {
                    Button("Off") {
                        viewModel.selectSubtitle(nil)
                    }
                    ForEach(viewModel.subtitles) { sub in
                        Button(sub.lang) {
                            viewModel.selectSubtitle(sub)
                        }
                    }
                } label: {
                    pillLabel(
                        icon: "captions.bubble",
                        text: viewModel.selectedSubtitle?.lang ?? "Subtitles"
                    )
                }

                // Episodes
                if viewModel.isSeries {
                    Menu {
                        ForEach(Array(viewModel.config.episodes.enumerated()), id: \.offset) { index, episode in
                            Button("S\(episode.season):E\(episode.episode) - \(episode.name)") {
                                viewModel.playEpisode(at: index)
                            }
                        }
                    } label: {
                        pillLabel(icon: "rectangle.stack", text: "Episodes")
                    }
                }

                // Download current source
                Button {
                    viewModel.downloadCurrentSource()
                    showDownloadToast = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        showDownloadToast = false
                    }
                } label: {
                    pillLabel(icon: "arrow.down.circle", text: "")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func pillLabel(icon: String, text: String) -> some View {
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

    // MARK: Subtitles

    @ViewBuilder
    private var subtitleOverlay: some View {
        if let cue = viewModel.currentCue {
            VStack {
                Spacer()
                Text(cue.text)
                    .font(.system(size: CGFloat(Int(Kotlin.shared.api.settings.subtitleTextSize))))
                    .foregroundColor(hexColor(Kotlin.shared.api.settings.subtitleColor, fallback: .white))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 6)
                    .background(
                        Kotlin.shared.api.settings.subtitleBackgroundColor.isEmpty
                            ? Color.clear
                            : hexColor(Kotlin.shared.api.settings.subtitleBackgroundColor, fallback: .black).opacity(0.55)
                    )
                    .shadow(color: .black, radius: 2)
                    .padding(.bottom, viewModel.controlsVisible ? 120 : 40)
            }
            .allowsHitTesting(false)
        }
    }

    private func hexColor(_ hexString: String, fallback: Color) -> Color {
        let cleaned = hexString.replacingOccurrences(of: "#", with: "")
        guard let value = UInt32(cleaned, radix: 16), cleaned.count == 6 else {
            return fallback
        }
        return Color(hex: value)
    }

    // MARK: Error

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 34))
                .foregroundColor(.yellow)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            HStack(spacing: 14) {
                if viewModel.links.count > 1 {
                    Button("Try next source") {
                        let next = (viewModel.currentLinkIndex + 1) % viewModel.links.count
                        viewModel.switchLink(next)
                    }
                    .buttonStyle(.bordered)
                }
                Button("Reload sources") {
                    viewModel.resolveLinks()
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.75).ignoresSafeArea())
    }

    // MARK: Helpers

    private func timeString(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Forces landscape while the player is open (like the Android player).
    private func requestLandscape(_ landscape: Bool) {
        if #available(iOS 16.0, *) {
            let orientation: UIInterfaceOrientationMask = landscape ? [.landscape] : [.portrait]
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            for scene in scenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
            }
        } else {
            UIDevice.current.setValue(
                landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue,
                forKey: "orientation"
            )
            UINavigationController.attemptRotationToDeviceOrientation()
        }
    }
}

/// Holds the AVPlayerLayer for PiP so it survives the SwiftUI teardown.
final class PlayerLayerHost {
    static var layer: AVPlayerLayer?

    static func `layer`(for player: AVPlayer) -> AVPlayerLayer {
        if let existing = layer {
            existing.player = player
            return existing
        }
        let newLayer = AVPlayerLayer()
        newLayer.player = player
        newLayer.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        layer = newLayer
        return newLayer
    }
}

private extension View {
    func onDoubleTapGesture(action: @escaping (CGPoint) -> Void) -> some View {
        gesture(
            TapGesture(count: 2).onEnded {
                action(CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY))
            }
        )
    }
}
