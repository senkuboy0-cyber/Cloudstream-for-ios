import SwiftUI
import Shared

/// The player's error state. When nothing playable came back at all the
/// player closes itself after a moment (requirement 8).
extension PlayerView {
    func errorOverlay(_ message: String) -> some View {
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
}
