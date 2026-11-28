import Foundation
import Shared

/// Central access point to the Kotlin Multiplatform layer.
final class Kotlin {
    static let shared = Kotlin()

    let api: CloudStreamApi

    private init() {
        api = ApiKt.createCloudStreamApi()
    }

    /// Registers the WKWebView-based Cloudflare/captcha resolver at startup.
    func setup() {
        ApiKt.setWebViewUserAgent(userAgent: WKWebViewResolverBridge.webViewUserAgent)
        ApiKt.setWebViewResolverHandler(handler: WKWebViewResolverBridge())
        ApiKt.setupCloudStreamRuntime()
    }
}

struct KotlinError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Async bridges from Kotlin suspend functions (completion handlers) to
/// Swift async/await.
enum KotlinAsync {
    static func call<T: AnyObject>(
        _ body: @escaping (@escaping (T?, Error?) -> Void) -> Void
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            body { value, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let value {
                    continuation.resume(returning: value)
                } else {
                    continuation.resume(throwing: KotlinError(message: "Unexpected null result"))
                }
            }
        }
    }

    static func callOptional<T: AnyObject>(
        _ body: @escaping (@escaping (T?, Error?) -> Void) -> Void
    ) async throws -> T? {
        try await withCheckedThrowingContinuation { continuation in
            body { value, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: value)
                }
            }
        }
    }
}

// Shared KMP types are imported from the `Shared` module. The helpers below
// normalize the Objective-C export surface into plain Swift values.

extension SearchResponse {
    var swiftName: String { name }
    var swiftUrl: String { url }
    var swiftApiName: String { apiName }
    var swiftPosterUrl: String? { posterUrl }

    var typeInternalId: Int {
        Int(Kotlin.shared.api.searchResponseTypeInternalId(item: self))
    }

    var scoreLabel: String? {
        Kotlin.shared.api.searchResponseScoreLabel(item: self)
    }

    var qualityLabel: String? {
        Kotlin.shared.api.searchResponseQualityLabel(item: self)
    }
}

extension LoadResponse {
    var typeInternalId: Int {
        Int(Kotlin.shared.api.loadResponseTypeInternalId(resp: self))
    }

    var scoreLabel: String? {
        Kotlin.shared.api.loadResponseScoreLabel(resp: self)
    }

    var metaLine: String? {
        Kotlin.shared.api.loadResponseMetaLine(resp: self)
    }

    var swiftTags: [String] {
        (tags as? [String]) ?? []
    }

    var swiftRecommendations: [SearchResponse] {
        (recommendations as? [SearchResponse]) ?? []
    }

    var swiftActors: [ActorData] {
        (actors as? [ActorData]) ?? []
    }
}

/// Normalized episode card used by the result screen.
struct UIEpisode: Identifiable, Equatable {
    let data: String
    let name: String
    let season: Int
    let episode: Int
    let posterUrl: String?
    let index: Int
    var watched: Bool
    let progressPercent: Int
    let episodeId: Int
    let parentId: Int

    var id: String { "\(season)-\(episode)-\(index)-\(data)" }
}

extension CloudStreamApi {
    /// Converts a Kotlin [Episode] list into Swift UI cards with watch state.
    func uiEpisodes(responseUrl: String, responseName: String, apiName: String, episodes: [Episode]) -> [UIEpisode] {
        let cards = episodeCards(responseUrl: responseUrl, responseName: responseName, apiName: apiName, episodes: episodes)
        let list = (cards.items as? [EpisodeCard]) ?? []
        return list.map { card in
            UIEpisode(
                data: card.data,
                name: card.name,
                season: Int(card.season),
                episode: Int(card.episode),
                posterUrl: card.posterUrl,
                index: Int(card.index),
                watched: card.watched,
                progressPercent: Int(card.progressPercent),
                episodeId: Int(card.episodeId),
                parentId: Int(card.parentId)
            )
        }
    }
}

/// A playable link normalized for the player.
struct UILink: Identifiable, Equatable {
    let url: String
    let name: String
    let referer: String
    let quality: Int
    let isM3u8: Bool
    let isDash: Bool
    let headers: [String: String]

    var id: String { "\(name)-\(quality)-\(url)" }

    var qualityLabel: String {
        // CloudStream labels a source by its own quality (1080p, 720p, …);
        // "(Auto)" only marks an HLS link whose quality is unknown.
        if quality > 0 { return "\(name) \(quality)p" }
        if isM3u8 { return "\(name) (Auto)" }
        return name
    }
}

extension CloudStreamApi {
    static func normalizeLinks(_ result: MediaLinksResult) -> [UILink] {
        let links = (result.links as? [ExtractorLink]) ?? []
        return links.map { link in
            UILink(
                url: link.url,
                name: link.name,
                referer: link.referer,
                quality: Int(Kotlin.shared.api.extractorLinkQuality(link: link)),
                isM3u8: link.isM3u8,
                isDash: link.isDash,
                headers: (link.headers as? [String: String]) ?? [:]
            )
        }
    }

    static func normalizeSubtitles(_ result: MediaLinksResult) -> [UISubtitle] {
        let subs = (result.subtitles as? [SubtitleFile]) ?? []
        return subs.map { sub in
            UISubtitle(lang: sub.lang, url: sub.url)
        }
    }
}

struct UISubtitle: Identifiable, Equatable {
    let lang: String
    let url: String
    var id: String { "\(lang)-\(url)" }
}

/// Continue-watching card.
struct UIResumeCard: Identifiable {
    let name: String
    let url: String
    let apiName: String
    let posterUrl: String?
    let parentId: Int
    let episode: Int
    let season: Int
    let positionMs: Int64
    let durationMs: Int64

    var id: Int { parentId }

    var progress: Double {
        durationMs > 0 ? min(1.0, Double(positionMs) / Double(durationMs)) : 0
    }
}

extension CloudStreamApi {
    func uiResumeCards() -> [UIResumeCard] {
        let cards = (getResumeCards() as? [ResumeCard]) ?? []
        return cards.map { card in
            UIResumeCard(
                name: card.name,
                url: card.url,
                apiName: card.apiName,
                posterUrl: card.posterUrl,
                parentId: Int(card.parentId),
                episode: Int(card.episode),
                season: Int(card.season),
                positionMs: card.positionMs,
                durationMs: card.durationMs
            )
        }
    }
}

/// Library card.
struct UILibraryCard: Identifiable {
    let name: String
    let url: String
    let apiName: String
    let posterUrl: String?
    let typeInternalId: Int
    let time: Int64

    var id: String { "\(apiName)-\(url)" }
}

extension CloudStreamApi {
    func uiBookmarkCards() -> [UILibraryCard] {
        let cards = (getBookmarkCards() as? [LibraryCard]) ?? []
        return cards.map {
            UILibraryCard(name: $0.name, url: $0.url, apiName: $0.apiName, posterUrl: $0.posterUrl, typeInternalId: Int($0.typeInternalId), time: $0.time)
        }
    }

    func uiSubscriptionCards() -> [UILibraryCard] {
        let cards = (getSubscriptionCards() as? [LibraryCard]) ?? []
        return cards.map {
            UILibraryCard(name: $0.name, url: $0.url, apiName: $0.apiName, posterUrl: $0.posterUrl, typeInternalId: Int($0.typeInternalId), time: $0.time)
        }
    }

    func uiFavoriteCards() -> [UILibraryCard] {
        let cards = (getFavoriteCards() as? [LibraryCard]) ?? []
        return cards.map {
            UILibraryCard(name: $0.name, url: $0.url, apiName: $0.apiName, posterUrl: $0.posterUrl, typeInternalId: Int($0.typeInternalId), time: $0.time)
        }
    }
}
