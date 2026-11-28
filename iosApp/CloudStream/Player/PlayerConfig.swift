import Foundation

/// Player configuration passed from the result screen.
struct PlayerConfig: Identifiable {
    let resultUrl: String?
    let apiName: String?
    let resultName: String
    let posterUrl: String?
    /// Wide backdrop shown behind the loading screen (CloudStream's ResultFragment does the same).
    let backdropUrl: String?
    /// The title's logo image, shown on the loading screen when the provider has one.
    let logoUrl: String?
    let episodes: [UIEpisode]
    let startIndex: Int
    let resumePositionMs: Int64
    let directUrl: URL?
    /// CS3 engine data string when the source is an extension provider.
    let extensionData: String?

    init(
        resultUrl: String?,
        apiName: String?,
        resultName: String,
        posterUrl: String?,
        backdropUrl: String? = nil,
        logoUrl: String? = nil,
        episodes: [UIEpisode],
        startIndex: Int,
        resumePositionMs: Int64,
        directUrl: URL? = nil,
        extensionData: String? = nil
    ) {
        self.resultUrl = resultUrl
        self.apiName = apiName
        self.resultName = resultName
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.logoUrl = logoUrl
        self.episodes = episodes
        self.startIndex = startIndex
        self.resumePositionMs = resumePositionMs
        self.directUrl = directUrl
        self.extensionData = extensionData
    }

    var id: String {
        directUrl?.absoluteString ?? "\(resultUrl ?? "unknown")-\(startIndex)"
    }

    static func direct(url: URL, title: String) -> PlayerConfig {
        PlayerConfig(
            resultUrl: nil,
            apiName: nil,
            resultName: title,
            posterUrl: nil,
            episodes: [],
            startIndex: 0,
            resumePositionMs: 0,
            directUrl: url
        )
    }
}
