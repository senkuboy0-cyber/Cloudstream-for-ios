import Foundation

/// Models for data returned by CloudStream extensions through the CS3 engine.
/// The JSON shapes match the engine's mappers (verified against the engine).

// MARK: - Extension screens (windows the engine's UiTree publishes)

/// One view of an extension screen's tree, as the engine's `UiTree.node` writes
/// it: only kind, state and structure — never sizes or colours. The id is the
/// engine's node number; actions sent back with `uiAction` use it.
struct ExtensionUiNode: Identifiable {
    let id: Int
    let kind: String
    var text: String?
    var hint: String?
    /// text, number, password, email, url or multiline.
    var input: String?
    var checked: Bool?
    var heading: Bool
    var tappable: Bool
    var label: String?
    var enabled: Bool
    var weight: Double?
    var options: [String]
    var selected: Int?
    var value: Int?
    var max: Int?
    var children: [ExtensionUiNode]

    init?(json: [String: Any]) {
        guard let id = (json["id"] as? NSNumber)?.intValue,
              let kind = json["kind"] as? String else { return nil }
        self.id = id
        self.kind = kind
        text = json["text"] as? String
        hint = json["hint"] as? String
        input = json["input"] as? String
        checked = (json["checked"] as? NSNumber)?.boolValue
        heading = json["heading"] as? Bool ?? false
        tappable = json["tappable"] as? Bool ?? false
        label = json["label"] as? String
        enabled = json["enabled"] as? Bool ?? true
        weight = (json["weight"] as? NSNumber)?.doubleValue
        options = json["options"] as? [String] ?? []
        selected = (json["selected"] as? NSNumber)?.intValue
        value = (json["value"] as? NSNumber)?.intValue
        max = (json["max"] as? NSNumber)?.intValue
        children = (json["children"] as? [[String: Any]])?.compactMap(ExtensionUiNode.init) ?? []
    }

    /// A title-ish view's words: its text, else its content description.
    var words: String? {
        if let text, !text.isEmpty { return text }
        if let label, !label.isEmpty { return label }
        return nil
    }
}

/// One window of an extension screen, as the engine's `UiTree.window` writes
/// it. `kind` is the host's window style ("dialog", "sheet" or "alert");
/// a window holding the extension's own web page carries a `page` node.
struct ExtensionUiWindow: Identifiable {
    let id: String
    let kind: String
    let title: String?
    let cancelable: Bool
    let fullScreen: Bool
    let root: ExtensionUiNode?

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String,
              let kind = json["kind"] as? String else { return nil }
        self.id = id
        self.kind = kind
        title = json["title"] as? String
        cancelable = json["cancelable"] as? Bool ?? true
        fullScreen = json["fullScreen"] as? Bool ?? false
        root = (json["root"] as? [String: Any]).flatMap(ExtensionUiNode.init)
    }
}

/// One extension screen open in the app: the engine's `ui` event payload.
/// Windows come bottom to top; the app shows the last one, and the engine
/// republishes the rest when it closes.
struct ExtensionUiScreen: Identifiable {
    let id: Int
    let pluginPath: String
    var windows: [ExtensionUiWindow]

    init?(event: [String: Any]) {
        guard let id = (event["session"] as? NSNumber)?.intValue else { return nil }
        self.id = id
        pluginPath = event["plugin"] as? String ?? ""
        windows = (event["windows"] as? [[String: Any]])?.compactMap(ExtensionUiWindow.init) ?? []
    }

    /// The window the person sees: the last one published.
    var topWindow: ExtensionUiWindow? { windows.last }
}

struct ExtensionProvider: Identifiable, Hashable {
    let name: String
    let mainUrl: String
    let lang: String
    let types: [String]
    let hasMainPage: Bool
    let sections: [String]
    let pluginPath: String

    var id: String { "\(pluginPath)-\(name)" }

    init?(json: [String: Any], pluginPath: String) {
        guard let name = json["name"] as? String else { return nil }
        self.name = name
        self.mainUrl = json["mainUrl"] as? String ?? ""
        self.lang = json["lang"] as? String ?? ""
        self.types = json["types"] as? [String] ?? []
        self.hasMainPage = json["hasMainPage"] as? Bool ?? false
        self.sections = json["sections"] as? [String] ?? []
        self.pluginPath = pluginPath
    }
}

struct ExtensionLoadAnswer {
    let pluginName: String
    let version: Int
    let providers: [ExtensionProvider]
    let hasSettings: Bool

    init?(json: [String: Any], pluginPath: String) {
        guard let pluginName = json["plugin"] as? String else { return nil }
        self.pluginName = pluginName
        self.version = json["version"] as? Int ?? 1
        self.hasSettings = json["hasSettings"] as? Bool ?? false
        let rawProviders = json["providers"] as? [[String: Any]] ?? []
        providers = rawProviders.compactMap { ExtensionProvider(json: $0, pluginPath: pluginPath) }
    }
}

/// A search / main page item normalized for the app's card views.
struct ExtensionSearchItem {
    let name: String
    let url: String
    let apiName: String
    let posterUrl: String?
    let year: Int?
    let type: String
    let score: Double?
    let quality: Int?

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String, let url = json["url"] as? String else { return nil }
        self.name = name
        self.url = url
        self.apiName = json["apiName"] as? String ?? ""
        self.posterUrl = json["posterUrl"] as? String
        self.year = json["year"] as? Int
        self.type = json["type"] as? String ?? "Movie"
        self.score = json["score"] as? Double
        self.quality = json["quality"] as? Int
    }

    /// TvType internal ids matching the shared Kotlin module (Movie 1, TvSeries 3, Cartoon 4, Anime 5, AsianDrama 9).
    var typeInternalId: Int {
        switch type {
        case "TvSeries": return 3
        case "Cartoon": return 4
        case "Anime": return 5
        case "AsianDrama": return 9
        case "Torrent": return 7
        case "Documentary": return 8
        case "OVA": return 6
        case "Others": return 10
        default: return 1 // Movie
        }
    }

    var scoreLabel: String? {
        guard let score, score >= 0.1 else { return nil }
        return String(format: "%.1f", score)
    }

    var qualityLabel: String? {
        guard let quality else { return nil }
        switch quality {
        case 1: return "Cam"
        case 2: return "Screener"
        case 3: return "HQ"
        case 4: return "HD"
        case 5: return "Full HD"
        case 6: return "4K"
        default: return nil
        }
    }
}

struct ExtensionMainPageSection {
    let name: String
    let items: [ExtensionSearchItem]
}

struct ExtensionMainPage {
    let sections: [ExtensionMainPageSection]

    init(json: [String: Any]) {
        let raw = json["sections"] as? [[String: Any]] ?? []
        sections = raw.map { section in
            let items = (section["items"] as? [[String: Any]] ?? []).compactMap { ExtensionSearchItem(json: $0) }
            return ExtensionMainPageSection(name: section["name"] as? String ?? "", items: items)
        }
    }
}

struct ExtensionSearchPage {
    let items: [ExtensionSearchItem]
    let hasNext: Bool

    init(json: [String: Any]) {
        items = (json["items"] as? [[String: Any]] ?? []).compactMap { ExtensionSearchItem(json: $0) }
        hasNext = json["hasNext"] as? Bool ?? false
    }
}

struct ExtensionActor {
    let actorName: String
    let role: String?
    let image: String?

    init?(json: [String: Any]) {
        guard let actor = json["actor"] as? [String: Any], let actorName = actor["name"] as? String else { return nil }
        self.actorName = actorName
        role = json["role"] as? String
        image = actor["image"] as? String
    }
}

struct ExtensionEpisode {
    let name: String?
    let season: Int?
    let episode: Int?
    let posterUrl: String?
    let score: Double?
    let description: String?
    /// Air date in epoch milliseconds, when the source gave one.
    let dateMs: Double?
    /// Runtime in minutes, when the source gave one.
    let runTimeMinutes: Int?
    let data: String

    init?(json: [String: Any]) {
        guard let data = json["data"] as? String else { return nil }
        self.data = data
        name = json["name"] as? String
        season = json["season"] as? Int
        episode = json["episode"] as? Int
        posterUrl = json["posterUrl"] as? String
        score = json["score"] as? Double
        description = json["description"] as? String
        dateMs = ExtensionEpisode.dateMilliseconds(json["date"])
        runTimeMinutes = (json["runTime"] as? NSNumber)?.intValue
    }

    /// Sources send the air date as epoch seconds or milliseconds, either a
    /// number or its string form; normalize to milliseconds.
    private static func dateMilliseconds(_ raw: Any?) -> Double? {
        var value: Double?
        if let number = raw as? NSNumber {
            value = number.doubleValue
        } else if let text = raw as? String, let parsed = Double(text) {
            value = parsed
        }
        guard let value, value > 0 else { return nil }
        return value < 100_000_000_000 ? value * 1000 : value
    }
}

/// A `load` result: either a movie (dataUrl) or a series (episodes).
struct ExtensionLoadResult {
    let name: String
    let url: String
    let apiName: String
    let type: String
    let plot: String?
    let posterUrl: String?
    let backgroundPosterUrl: String?
    let logoUrl: String?
    let year: Int?
    let tags: [String]
    let score: Double?
    let contentRating: String?
    let actors: [ExtensionActor]
    let recommendations: [ExtensionSearchItem]
    let dataUrl: String?
    let episodes: [ExtensionEpisode]

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String, let url = json["url"] as? String else { return nil }
        self.name = name
        self.url = url
        self.apiName = json["apiName"] as? String ?? ""
        type = json["type"] as? String ?? "Movie"
        plot = json["plot"] as? String
        posterUrl = json["posterUrl"] as? String
        backgroundPosterUrl = json["backgroundPosterUrl"] as? String
        logoUrl = json["logoUrl"] as? String
        year = json["year"] as? Int
        tags = json["tags"] as? [String] ?? []
        score = json["score"] as? Double
        contentRating = json["contentRating"] as? String
        actors = (json["actors"] as? [[String: Any]] ?? []).compactMap { ExtensionActor(json: $0) }
        recommendations = (json["recommendations"] as? [[String: Any]] ?? []).compactMap { ExtensionSearchItem(json: $0) }
        dataUrl = json["dataUrl"] as? String
        episodes = (json["episodes"] as? [[String: Any]] ?? []).compactMap { ExtensionEpisode(json: $0) }
    }

    var isSeries: Bool {
        switch type {
        case "TvSeries", "Cartoon", "Anime", "AsianDrama": return true
        default: return false
        }
    }

    var scoreLabel: String? {
        guard let score, score >= 0.1 else { return nil }
        return String(format: "%.1f", score)
    }

    var metaLine: String? {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let contentRating { parts.append(contentRating) }
        if let scoreLabel { parts.append(scoreLabel) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }
}

/// An `ExtractorLink` from `loadLinks`.
struct ExtensionLink {
    let source: String
    let name: String
    let url: String
    let type: String
    let quality: Int
    let referer: String
    let headers: [String: String]

    init?(json: [String: Any]) {
        guard let url = json["url"] as? String else { return nil }
        self.url = url
        source = json["source"] as? String ?? ""
        name = json["name"] as? String ?? ""
        type = json["type"] as? String ?? "FILE"
        quality = json["quality"] as? Int ?? 0
        referer = json["referer"] as? String ?? ""
        headers = json["headers"] as? [String: String] ?? [:]
    }

    var isM3u8: Bool { type == "M3U8" }
    var isDash: Bool { type == "DASH" }

    var qualityLabel: String {
        if isM3u8 { return "\(name) (Auto)" }
        if quality > 0 { return "\(name) \(quality)p" }
        return name
    }
}

struct ExtensionSubtitle {
    let lang: String
    let url: String

    init?(json: [String: Any]) {
        guard let url = json["url"] as? String else { return nil }
        self.url = url
        lang = json["lang"] as? String ?? ""
    }
}

struct ExtensionLinksResult {
    let links: [ExtensionLink]
    let subtitles: [ExtensionSubtitle]
    /// False when the engine gave up within its timeout.
    let completed: Bool
    /// The extension's own failure message, when it errored out.
    let error: String?

    init(json: [String: Any]) {
        links = (json["links"] as? [[String: Any]] ?? []).compactMap { ExtensionLink(json: $0) }
        subtitles = (json["subtitles"] as? [[String: Any]] ?? []).compactMap { ExtensionSubtitle(json: $0) }
        completed = json["completed"] as? Bool ?? true
        error = json["error"] as? String
    }
}

// MARK: - Extension repositories

/// One extension entry in a CloudStream repository (repo.json).
struct RepositoryExtension: Identifiable {
    let name: String
    let internalName: String
    let url: String
    let descriptionText: String
    let version: Int
    let apiVersion: Int
    let authors: [String]
    let language: String
    let tvTypes: [String]
    let status: Int
    let repositoryName: String
    let repositoryIconUrl: String?

    var id: String { url }

    var languageLabel: String {
        switch language {
        case "en": return "English"
        case "hi": return "Hindi"
        case "bn": return "Bengali"
        case "es": return "Spanish"
        case "ar": return "Arabic"
        case "id": return "Indonesian"
        case "pt": return "Portuguese"
        case "ru": return "Russian"
        case "ta": return "Tamil"
        case "te": return "Telugu"
        case "ml": return "Malayalam"
        case "zh": return "Chinese"
        case "ja": return "Japanese"
        case "ko": return "Korean"
        case "fr": return "French"
        case "de": return "German"
        case "tr": return "Turkish"
        case "it": return "Italian"
        case "th": return "Thai"
        case "vi": return "Vietnamese"
        case "fil": return "Filipino"
        case "ms": return "Malay"
        default: return language.uppercased()
        }
    }

    var statusLabel: String {
        switch status {
        case 1: return "Working"
        case 2: return "Partly working"
        case 3: return "Broken"
        default: return "Unknown"
        }
    }

    var statusColor: Int {
        // 1 = green, 2 = yellow, 3 = red
        status
    }
}

/// A CloudStream extension repository added by the user.
struct ExtensionRepository: Identifiable, Codable {
    let url: String
    var name: String
    var iconUrl: String?

    var id: String { url }
}
