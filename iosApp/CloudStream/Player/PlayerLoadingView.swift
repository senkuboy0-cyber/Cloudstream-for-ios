import SwiftUI
import Shared

/// The "Starting stream…" screen (requirement 3): CloudStream shows the
/// title's backdrop behind its logo (or the plain title) while the sources
/// resolve — the player only appears once something plays.
struct PlayerLoadingView: View {
    let config: PlayerConfig
    let onBack: () -> Void

    var body: some View {
        ZStack {
            backdrop

            LinearGradient(
                colors: [Color.black.opacity(0.25), Color.black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                titleBlock

                Text("Starting stream...")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))

                ProgressView()
                    .tint(.white)
            }
            .padding(.horizontal, 32)

            VStack {
                HStack {
                    Spacer()
                    Button {
                        onBack()
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(14)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .padding(.trailing, 24)
                    .padding(.top, 16)
                }
                Spacer()
            }
        }
    }

    /// The wide poster as the background; plain black when there is none.
    private var backdrop: some View {
        ZStack {
            Color.black
            if let urlString = config.backdropUrl ?? config.posterUrl, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                            .ignoresSafeArea()
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    /// The provider's logo art when it has one, otherwise the title text.
    @ViewBuilder
    private var titleBlock: some View {
        if let urlString = config.logoUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 420, maxHeight: 240)
                        .shadow(color: .black, radius: 8)
                }
            }
        } else {
            Text(config.resultName)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .shadow(color: .black, radius: 6)
        }
    }
}
