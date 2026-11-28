import SwiftUI

// Floating header that fades in over the hero as the list scrolls: the
// title's logo (or the name) centered between a reserved back slot and a
// library toggle. A hairline separates it from the content, matching the
// flat surface look; the back control itself floats above the artwork
// independently, so it never moves while this header appears.

struct DetailFloatingHeader: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails
    let isSaved: Bool
    /// 0 = hidden, 1 = fully visible; driven by the scroll position.
    let progress: CGFloat
    /// The window's top safe-area inset; the row tucks under the status bar.
    let topInset: CGFloat
    let onToggleSaved: () -> Void

    /// The header slides up the last 20pt while fading in.
    private var translation: CGFloat { -20 + 20 * progress }

    /// Row top padding that clears the status bar without extra slack.
    private var headerTopPadding: CGFloat {
        max(topInset - 6, topInset * 0.8)
    }

    private var interactive: Bool { progress > 0.05 }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Color.white.opacity(0.15))
                .frame(height: 0.5)
        }
        .background(theme.scheme.blackBackground)
        .shadow(color: .black.opacity(0.18), radius: 4, x: 0, y: 2)
        .opacity(progress)
        .offset(y: translation)
        .animation(.easeOut(duration: 0.12), value: progress > 0.05)
    }

    private var header: some View {
        HStack(spacing: 0) {
            // The standalone back button occupies this slot from above;
            // keeping the empty space centers the logo like the design.
            Color.clear
                .frame(width: 40, height: 40)

            Spacer(minLength: 0)

            DetailFloatingHeaderLogo(url: meta.logo, fallbackName: meta.name)
                .padding(.horizontal, 10)

            Spacer(minLength: 0)

            Button(action: onToggleSaved) {
                Image(systemName: isSaved ? "checkmark" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    .frame(width: 40, height: 40)
            }
            .disabled(!interactive)
            .accessibilityLabel(isSaved ? "Remove from library" : "Add to library")
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .padding(.top, headerTopPadding)
    }
}

/// Header logo capped at 60% of the width (240pt max) and 42pt tall; falls
/// back to the title name when no logo exists or it fails to load.
private struct DetailFloatingHeaderLogo: View {
    @EnvironmentObject var theme: ThemeManager
    let url: String?
    let fallbackName: String

    @State private var image: UIImage?
    @State private var failed = false
    @State private var loadToken = UUID()

    private var logoWidth: CGFloat {
        min(UIScreen.main.bounds.width * 0.6, 240)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: logoWidth, maxHeight: 42)
            } else {
                Text(fallbackName)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: logoWidth)
            }
        }
        .onAppear { load() }
        .onChange(of: url) { _ in
            image = nil
            failed = false
            load()
        }
    }

    private func load() {
        guard let url, !url.isEmpty, image == nil, !failed else { return }
        let token = UUID()
        loadToken = token
        ImageLoader.shared.load(url: URL(string: url) ?? URL(fileURLWithPath: "/")) { result in
            DispatchQueue.main.async {
                guard token == loadToken else { return }
                switch result {
                case .success(let loaded):
                    image = loaded
                case .failure:
                    failed = true
                }
            }
        }
    }
}
