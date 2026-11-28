import SwiftUI

// "More like this" rail: horizontally scrolling poster cards that push a
// new details screen on tap.

struct DetailPosterRailSection: View {
    @EnvironmentObject var theme: ThemeManager
    let title: String
    let items: [MetaPreview]

    var body: some View {
        if !items.isEmpty {
            DetailSection(title: title) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(items) { item in
                            NavigationLink(destination: DetailDestinations.details(url: item.url, apiName: item.apiName, prefillTitle: item.name)) {
                                PosterCard(
                                    title: item.name,
                                    subtitle: nil,
                                    posterUrl: item.posterUrl,
                                    progress: nil,
                                    badge: item.qualityLabel
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }
}

/// Central place where the details screen pushes another details screen, so
/// every rail shares one navigation entry point.
enum DetailDestinations {
    @MainActor
    static func details(url: String, apiName: String, prefillTitle: String?) -> some View {
        DetailsScreen(url: url, apiName: apiName, prefillTitle: prefillTitle)
    }
}
