import SwiftUI

// Floating header that fades in over the hero as the list scrolls: a back
// chevron, the title's logo (or the name) centered, and a library toggle.
// A hairline separates it from the content, matching the flat surface look.

struct DetailFloatingHeader: View {
    @EnvironmentObject var theme: ThemeManager
    let meta: MetaDetails
    let isSaved: Bool
    /// 0 = hidden, 1 = fully visible; driven by the scroll position.
    let progress: CGFloat
    let onBack: () -> Void
    let onToggleSaved: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Color.white.opacity(0.15))
                .frame(height: 0.5)
        }
        .background(theme.scheme.blackBackground)
        .opacity(progress)
        .offset(y: (-20 + 20 * progress))
        .animation(.easeOut(duration: 0.12), value: progress > 0.05)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    .frame(width: 40, height: 40)
            }
            .opacity(progress > 0.05 ? 1 : 0)
            .disabled(progress <= 0.05)
            .accessibilityLabel("Back")

            Spacer(minLength: 10)

            DetailFloatingHeaderLogo(url: meta.logo, fallbackName: meta.name)
                .padding(.horizontal, 10)

            Spacer(minLength: 10)

            Button(action: onToggleSaved) {
                Image(systemName: isSaved ? "checkmark" : "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    .frame(width: 40, height: 40)
            }
            .opacity(progress > 0.05 ? 1 : 0)
            .disabled(progress <= 0.05)
            .accessibilityLabel(isSaved ? "Remove from library" : "Add to library")
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

/// Header logo at 42pt height capped at 240pt width; falls back to the
/// title name when no logo exists or it fails to load.
private struct DetailFloatingHeaderLogo: View {
    @EnvironmentObject var theme: ThemeManager
    let url: String?
    let fallbackName: String

    @State private var image: UIImage?
    @State private var failed = false
    @State private var loadToken = UUID()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 42)
            } else {
                Text(fallbackName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(DetailPalette.onBackground(theme.scheme))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: 240)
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
