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

/// Which picker sheet is open above the player.
enum PlayerMenuKind {
    case sources
    case speed
    case subtitles
    case episodes
}

/// Full screen player — port of FullScreenPlayer/GeneratorPlayer UI:
/// top bar, center transport controls, seek bar, source/track/speed/
/// subtitle/episode pickers, skip intro and PiP.
struct PlayerView: View {
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.dismiss) var dismiss
    @StateObject var viewModel: PlayerViewModel
    @ObservedObject var tracks: PlayerTracksModel
    @State var pipController: AVPictureInPictureController?
    @State var activeMenu: PlayerMenuKind?
    @State var showTrackMenu = false

    init(config: PlayerConfig) {
        let model = PlayerViewModel(config: config)
        _viewModel = StateObject(wrappedValue: model)
        _tracks = ObservedObject(wrappedValue: model.tracks)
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

            if viewModel.phase == .loadingLinks {
                PlayerLoadingView(config: viewModel.config, onBack: { dismiss() })
            }

            if viewModel.phase == .buffering {
                LoadingView(text: "Buffering...")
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
                skipIntroButton
            }

            if let kind = activeMenu {
                playerSelectionSheet(kind: kind)
            }

            if showTrackMenu {
                TrackMenuView(tracks: tracks) {
                    showTrackMenu = false
                }
            }
        }
        .onAppear {
            viewModel.onAutoExit = { dismiss() }
            viewModel.start()
            OrientationManager.shared.setLandscape(true)
            if #available(iOS 15.0, *) {
                pipController = AVPictureInPictureController(playerLayer: PlayerLayerHost.layer(for: viewModel.player))
            }
        }
        .onDisappear {
            OrientationManager.shared.setLandscape(false)
        }
        .persistentSystemOverlays(.hidden)
    }

    // MARK: Skip intro

    private var skipIntroButton: some View {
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

    // MARK: Subtitles

    @ViewBuilder
    var subtitleOverlay: some View {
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

    func hexColor(_ hexString: String, fallback: Color) -> Color {
        let cleaned = hexString.replacingOccurrences(of: "#", with: "")
        guard let value = UInt32(cleaned, radix: 16), cleaned.count == 6 else {
            return fallback
        }
        return Color(hex: value)
    }

    // MARK: Helpers

    func timeString(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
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
