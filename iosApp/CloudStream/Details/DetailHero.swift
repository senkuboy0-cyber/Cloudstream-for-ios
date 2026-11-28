import SwiftUI

// Cinematic hero at the top of the details screen: a full-width backdrop
// with a tall bottom gradient, the title's logo art (or the name as a
// headline) and the genre line underneath. The backdrop parallaxes at half
// scroll speed and stretches when the list is pulled down.

struct DetailHero: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails
    /// Content minY of the enclosing list: positive while pulled down past
    /// the top, negative while scrolled up.
    var scrollOffset: CGFloat
    /// Height = 1.33x the screen width, clamped like the artwork canvas.
    let heroHeight: CGFloat

    init(meta: MetaDetails, scrollOffset: CGFloat) {
        self.meta = meta
        self.scrollOffset = scrollOffset
        let width = UIScreen.main.bounds.width
        self.heroHeight = min(max(width * 1.33, 420), 760)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            backdrop
            bottomGradient
            titleBlock
        }
        .frame(width: UIScreen.main.bounds.width, height: heroHeight)
        .clipped()
    }

    // The backdrop parallaxes at half speed and zooms while overscrolling,
    // mirroring the classic pull-to-stretch artwork treatment.
    private var backdrop: some View {
        GeometryReader { geo in
            // The tracked offset is the content's minY: positive while
            // pulled down past the top (stretch), negative while scrolled
            // up (half-speed parallax).
            let pull = max(0, scrollOffset)
            let stretchScale = 1 + pull / max(1, geo.size.height)
            let parallax = -min(0, scrollOffset) * 0.5

            AsyncPosterImage(url: meta.background ?? meta.poster)
                .frame(width: geo.size.width, height: geo.size.height + pull)
                .scaleEffect(stretchScale, anchor: .top)
                .offset(y: parallax)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    // Seven-stop vertical gradient, transparent at the top down to the page
    // background at the bottom edge of the hero.
    private var bottomGradient: some View {
        let base = theme.scheme.blackBackground
        return LinearGradient(
            stops: [
                .init(color: base.opacity(0), location: 0),
                .init(color: base.opacity(0.04), location: 0.16),
                .init(color: base.opacity(0.14), location: 0.32),
                .init(color: base.opacity(0.34), location: 0.50),
                .init(color: base.opacity(0.62), location: 0.68),
                .init(color: base.opacity(0.84), location: 0.84),
                .init(color: base.opacity(1), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 320)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    // Logo artwork at 60% width, or the name as a centered headline spanning
    // the padded width when no logo loads; the first three genres join
    // beneath it.
    private var titleBlock: some View {
        VStack(spacing: 8) {
            DetailLogoImage(url: meta.logo, fallbackName: meta.name)

            if !meta.genres.isEmpty {
                Text(meta.genres.prefix(3).joined(separator: " • "))
                    .font(.system(size: 14))
                    .foregroundColor(DetailPalette.onSurfaceVariant(theme.scheme))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}

/// The hero's logo image with graceful fallback: when the url is missing or
/// fails to load, the title name renders as a large centered headline.
struct DetailLogoImage: View {
    @EnvironmentObject var theme: ThemeManager
    let url: String?
    let fallbackName: String

    @State private var image: UIImage?
    @State private var failed = false
    /// Unique id per load attempt so the async task can be superseded.
    @State private var loadToken = UUID()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: UIScreen.main.bounds.width * 0.6, maxHeight: 80)
            } else if failed || url == nil || url?.isEmpty == true {
                headline
            } else {
                headline
                    .opacity(0)
                    .overlay(ProgressView())
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { load() }
        .onChange(of: url) { _ in
            image = nil
            failed = false
            load()
        }
    }

    private var headline: some View {
        Text(fallbackName)
            .font(.system(size: 34, weight: .bold))
            .foregroundColor(DetailPalette.onBackground(theme.scheme))
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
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
