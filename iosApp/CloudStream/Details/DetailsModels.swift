import Foundation
import Shared

// Data models for the details screen. One flat metadata object carries
// everything the screen renders; episode entries are grouped per season the
// same way the layout expects (specials always sort last).

/// A cast entry shown as a circular avatar with a name and optional role.
struct MetaPerson: Identifiable, Hashable {
    let name: String
    let role: String?
    let photo: String?

    var id: String { "\(name)-\(role ?? "")-\(photo ?? "")" }

    /// Two-letter initials drawn inside the avatar when no photo exists.
    var initials: String {
        let parts = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .filter { !$0.isEmpty }
        switch parts.count {
        case 0: return ""
        case 1: return String(parts[0].prefix(2)).uppercased()
        default:
            let first = String(parts[0].prefix(1)).uppercased()
            let last = String(parts[parts.count - 1].prefix(1)).uppercased()
            return first + last
        }
    }
}

/// A poster card used by the "More like this" rail.
struct MetaPreview: Identifiable, Hashable {
    let name: String
    let url: String
    let apiName: String
    let posterUrl: String?
    let typeInternalId: Int
    let qualityLabel: String?
    let scoreLabel: String?

    var id: String { "\(apiName)-\(url)" }
}

/// One playable episode or standalone video entry.
struct MetaVideo: Identifiable, Hashable {
    /// The engine's playback data string; also serves as the identity.
    let data: String
    let title: String
    let season: Int?
    let episode: Int?
    let thumbnail: String?
    let overview: String?
    /// Air date in epoch milliseconds, when the source gave one.
    let releasedMs: Double?
    let rating: Double?
    /// Runtime in minutes, when the source provides one.
    let runTimeMinutes: Int?
    let available: Bool
    /// Global position inside the response's episode list.
    let index: Int

    var id: String { data }

    /// Compact code pill shown on the card, e.g. "S1:E2".
    var episodeBadge: String {
        switch (season, episode) {
        case (nil, nil): return "Episode"
        case (let s?, nil): return "S\(s)"
        case (nil, let e?): return "E\(e)"
        case (let s?, let e?): return "S\(s):E\(e)"
        }
    }

    var seasonEpisodeKey: (season: Int, episode: Int)? {
        guard let season, let episode else { return nil }
        return (season, episode)
    }
}

/// Everything the details screen shows about one title.
struct MetaDetails {
    /// The title's page url — the stable key used for saved seasons.
    let id: String
    let isSeries: Bool
    let name: String
    let providerApiName: String
    let poster: String?
    let background: String?
    let logo: String?
    let descriptionText: String?
    /// Start year string when the source gave one.
    let releaseInfo: String?
    /// True when a show is marked completed (closes the release range).
    let isEnded: Bool
    let score: Double?
    let ageRating: String?
    /// Minutes, when the source gives a runtime for the whole title.
    let runtimeMinutes: Int?
    let genres: [String]
    let cast: [MetaPerson]
    let videos: [MetaVideo]
    let moreLikeThis: [MetaPreview]
    /// Movie playback data string for the engine (nil for shows).
    let dataUrl: String?

    /// Episodes grouped by normalized season, specials last, each season
    /// ordered by episode number then air date then title.
    var groupedEpisodes: [Int: [MetaVideo]] {
        let numbered = videos.filter { $0.season != nil || $0.episode != nil }
        guard !numbered.isEmpty else { return [:] }
        let sorted = numbered.sorted { lhs, rhs in
            let lKey = MetaDetails.seasonSortKey(lhs.season)
            let rKey = MetaDetails.seasonSortKey(rhs.season)
            if lKey != rKey { return lKey < rKey }
            let lEp = lhs.episode ?? Int.max
            let rEp = rhs.episode ?? Int.max
            if lEp != rEp { return lEp < rEp }
            let lDate = lhs.releasedMs ?? 0
            let rDate = rhs.releasedMs ?? 0
            if lDate != rDate { return lDate < rDate }
            return lhs.title < rhs.title
        }
        var grouped: [Int: [MetaVideo]] = [:]
        for entry in sorted {
            grouped[MetaDetails.normalizeSeason(entry.season), default: []].append(entry)
        }
        return grouped
    }

    var sortedSeasons: [Int] {
        groupedEpisodes.keys.sorted { MetaDetails.seasonSortKey($0) < MetaDetails.seasonSortKey($1) }
    }

    /// Season 0 and below are specials; they sort after every real season.
    static func seasonSortKey(_ season: Int?) -> Int {
        guard let season, season > 0 else { return Int.max }
        return season
    }

    static func normalizeSeason(_ season: Int?) -> Int {
        guard let season, season > 0 else { return 0 }
        return season
    }

    func seasonLabel(_ season: Int) -> String {
        season <= 0 ? "Specials" : "Season \(season)"
    }
}

// MARK: - Builders from engine / shared API answers

extension MetaDetails {
    /// Builds the screen model from an extension provider's load answer.
    init(url: String, providerApiName: String, result: ExtensionLoadResult) {
        self.init(
            id: url,
            isSeries: result.isSeries,
            name: result.name,
            providerApiName: result.apiName.isEmpty ? providerApiName : result.apiName,
            poster: result.posterUrl,
            background: result.backgroundPosterUrl ?? result.posterUrl,
            logo: result.logoUrl,
            descriptionText: result.plot,
            releaseInfo: result.year.map(String.init),
            isEnded: false,
            score: result.score,
            ageRating: result.contentRating,
            runtimeMinutes: nil,
            genres: result.tags,
            cast: result.actors.map { actor in
                MetaPerson(name: actor.actorName, role: actor.role, photo: actor.image)
            },
            videos: result.episodes.enumerated().map { index, episode in
                MetaVideo(
                    data: episode.data,
                    title: episode.name ?? "Episode \(episode.episode ?? index + 1)",
                    season: episode.season,
                    episode: episode.episode,
                    thumbnail: episode.posterUrl,
                    overview: episode.description,
                    releasedMs: episode.dateMs,
                    rating: episode.score,
                    runTimeMinutes: episode.runTimeMinutes,
                    available: true,
                    index: index
                )
            },
            moreLikeThis: result.recommendations.map { rec in
                MetaPreview(
                    name: rec.name,
                    url: rec.url,
                    apiName: rec.apiName,
                    posterUrl: rec.posterUrl,
                    typeInternalId: rec.typeInternalId,
                    qualityLabel: rec.qualityLabel,
                    scoreLabel: rec.scoreLabel
                )
            },
            dataUrl: result.dataUrl
        )
    }

    /// Builds the screen model from the shared Kotlin API's load answer.
    init(url: String, providerApiName: String, response: LoadResponse) {
        let api = Kotlin.shared.api
        let typeInternalId = api.loadResponseTypeInternalId(resp: response)
        let isSeries = [3, 4, 5, 9].contains(typeInternalId)
        let episodes = ((response as? TvSeriesLoadResponse)?.episodes as? [Episode]) ?? []
        let year = api.loadResponseYear(resp: response)
        let scoreLabel = api.loadResponseScoreLabel(resp: response)

        self.init(
            id: url,
            isSeries: isSeries,
            name: response.name,
            providerApiName: response.apiName,
            poster: response.posterUrl,
            background: response.backgroundPosterUrl ?? response.posterUrl,
            logo: response.logoUrl,
            descriptionText: response.plot,
            releaseInfo: year.map { String($0.intValue) },
            isEnded: api.loadResponseIsEnded(resp: response),
            score: scoreLabel.flatMap(Double.init),
            ageRating: api.loadResponseContentRating(resp: response),
            runtimeMinutes: api.loadResponseDurationMinutes(resp: response).map { Int($0.intValue) },
            genres: response.swiftTags,
            cast: response.swiftActors.map { actorData in
                MetaPerson(
                    name: actorData.actor.name,
                    role: actorData.roleString ?? actorData.role?.name,
                    photo: actorData.actor.image
                )
            },
            videos: episodes.enumerated().map { index, episode in
                MetaVideo(
                    data: episode.data,
                    title: episode.name ?? "Episode \(episode.episode?.intValue ?? index + 1)",
                    season: episode.season.map { Int($0.intValue) },
                    episode: episode.episode.map { Int($0.intValue) },
                    thumbnail: episode.posterUrl,
                    overview: episode.description,
                    releasedMs: EpisodeTimestamp.milliseconds(episode.date?.doubleValue),
                    rating: episode.score.flatMap {
                        Double($0.to10String(decimals: 1))
                    },
                    runTimeMinutes: episode.runTime.map { Int($0.intValue) },
                    available: true,
                    index: index
                )
            },
            moreLikeThis: response.swiftRecommendations.map { rec in
                MetaPreview(
                    name: rec.name,
                    url: rec.url,
                    apiName: rec.apiName,
                    posterUrl: rec.posterUrl,
                    typeInternalId: rec.typeInternalId,
                    qualityLabel: rec.qualityLabel,
                    scoreLabel: rec.scoreLabel
                )
            },
            dataUrl: (response as? MovieLoadResponse)?.dataUrl
        )
    }
}

/// Normalizes air-date timestamps that may arrive in seconds or milliseconds.
enum EpisodeTimestamp {
    static func milliseconds(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value < 100_000_000_000 ? value * 1000 : value
    }
}

// MARK: - Formatting helpers

enum DetailsFormat {
    /// "1h 25m", "2h" or "45m" from a minute count.
    static func runtime(fromMinutes minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest)m"
        case (_, 0): return "\(hours)h"
        default: return "\(hours)h \(rest)m"
        }
    }

    /// Parses runtime text like "2h 5m", "1:30" or plain minutes.
    static func runtime(fromText raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let value = raw.trimmingCharacters(in: .whitespaces)
        let hourToken = value.range(of: "(\\d+)\\s*h", options: .regularExpression)
        let minuteToken = value.range(of: "(\\d+)\\s*m", options: .regularExpression)
        if hourToken != nil || minuteToken != nil {
            var total = 0
            if let hourToken {
                total += (Int(value[hourToken].filter(\.isNumber)) ?? 0) * 60
            }
            if let minuteToken {
                total += Int(value[minuteToken].filter(\.isNumber)) ?? 0
            }
            return runtime(fromMinutes: total)
        }
        if let minutes = Int(value.filter(\.isNumber)) {
            return runtime(fromMinutes: minutes)
        }
        return value
    }

    /// One decimal place, e.g. 7.35 -> "7.4".
    static func scoreLabel(_ score: Double?) -> String? {
        guard let score, score > 0.05 else { return nil }
        let rounded = (score * 10).rounded() / 10
        return String(format: "%.1f", rounded)
    }

    /// Compact air date under the episode title, e.g. "Jan 5, 2024".
    static func airDate(_ ms: Double?) -> String? {
        guard let ms, ms > 0 else { return nil }
        let date = Date(timeIntervalSince1970: ms / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    /// Release line under the hero: movies show the year; shows show a range
    /// or an open range depending on the status.
    static func releaseLine(releaseInfo: String?, isEnded: Bool, isSeries: Bool) -> String? {
        guard let raw = releaseInfo?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if !isSeries { return raw }
        return isEnded ? raw : "\(raw) -"
    }
}
