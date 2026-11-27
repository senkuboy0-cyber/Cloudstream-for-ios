import SwiftUI
import Shared

// Shared UI components matching CloudStream's Android widgets
// (poster cards, rows, badges) — same look, same spacing philosophy.

/// Poster card used on the home page, search grid and recommendations.
struct PosterCard: View {
    @EnvironmentObject var theme: ThemeManager

    let title: String
    let subtitle: String?
    let posterUrl: String?
    let progress: Double?
    let badge: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                AsyncPosterImage(url: posterUrl)
                    .frame(height: 165)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(theme.scheme.boxItemBackground)
                    )

                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.scheme.accent)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .padding(4)
                }
            }

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.scheme.textColor)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(theme.scheme.grayTextColor)
                    .lineLimit(1)
            }

            if let progress, progress > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.scheme.iconGrayBackground)
                            .frame(height: 4)
                        Capsule()
                            .fill(theme.scheme.accent)
                            .frame(width: geo.size.width * CGFloat(min(1, progress)), height: 4)
                    }
                }
                .frame(height: 4)
            }
        }
        .frame(width: 110)
    }
}

/// Async poster loader with caching (mirrors the Coil image pipeline).
struct AsyncPosterImage: View {
    let url: String?
    @State private var image: UIImage?
    @State private var loadFailed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if loadFailed {
                ZStack {
                    Color(hex: 0x1C1C20)
                    Image(systemName: "film")
                        .foregroundColor(.gray)
                }
            } else {
                ZStack {
                    Color(hex: 0x1C1C20)
                    ProgressView()
                }
            }
        }
        .onAppear {
            loadImage()
        }
        .onChange(of: url) { _ in
            image = nil
            loadFailed = false
            loadImage()
        }
    }

    private func loadImage() {
        guard image == nil, !loadFailed, let url, let requestUrl = URL(string: url) else { return }
        ImageLoader.shared.load(url: requestUrl) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let loaded):
                    self.image = loaded
                case .failure:
                    self.loadFailed = true
                }
            }
        }
    }
}

/// Simple in-memory + disk image cache, like Coil on Android.
final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.urlCache = URLCache(memoryCapacity: 50_000_000, diskCapacity: 200_000_000)
        session = URLSession(configuration: configuration)
    }

    func load(url: URL, completion: @escaping (Result<UIImage, Error>) -> Void) {
        if let cached = cache.object(forKey: url as NSURL) {
            completion(.success(cached))
            return
        }
        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        session.dataTask(with: request) { data, _, error in
            if let error {
                completion(.failure(error))
                return
            }
            if let data, let image = UIImage(data: data) {
                self.cache.setObject(image, forKey: url as NSURL)
                completion(.success(image))
            } else {
                completion(.failure(KotlinError(message: "Invalid image data")))
            }
        }.resume()
    }
}

/// Horizontally scrolling row with a title — mirrors HomeFragment rows.
struct HomeRowView<Content: View>: View {
    @EnvironmentObject var theme: ThemeManager

    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(theme.scheme.textColor)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    content()
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

/// Centered loading spinner.
struct LoadingView: View {
    @EnvironmentObject var theme: ThemeManager
    var text: String = "Loading..."

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .scaleEffect(1.2)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(theme.scheme.grayTextColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cloudStreamBackground(theme.scheme)
    }
}

/// Error state with retry button.
struct ErrorStateView: View {
    @EnvironmentObject var theme: ThemeManager
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundColor(theme.scheme.grayTextColor)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(theme.scheme.grayTextColor)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button(action: retry) {
                Text("Retry")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(theme.scheme.accent)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cloudStreamBackground(theme.scheme)
    }
}

/// Primary full-width button (Play / Resume) — mirrors the Android styling.
struct PrimaryButton: View {
    @EnvironmentObject var theme: ThemeManager
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(theme.scheme.accent)
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}
