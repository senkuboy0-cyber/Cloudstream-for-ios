import Combine
import Foundation

/// Manages the CS3 engine and the app's installed CloudStream extensions:
/// engine start-up (lazy), installing and removing extensions, the
/// repository list, and provider calls for the rest of the app.
///
/// Ported from SkyStream's CloudStreamEngineHost (lib/core/cloudstream).
@MainActor
final class ExtensionStore: ObservableObject {
    static let shared = ExtensionStore()

    // MARK: Published state

    /// Installed extensions, newest first.
    @Published private(set) var installed: [InstalledExtension] = []

    /// Kept background windows per extension (its Support button), title list.
    @Published private(set) var supportPopups: [String: [String]] = [:]

    /// The extension screen open in the app now (its settings, or a window
    /// shown while the person waits on it). The views render it as a sheet.
    @Published var extensionScreen: ExtensionUiScreen?

    /// The session id behind [extensionScreen], kept while the sheet shows:
    /// the person's own dismissal must still reach the engine, and the
    /// binding may be nil by the time the dismissal callback runs.
    private var openSessionId: Int?

    /// Extension repositories the user added.
    @Published private(set) var repositories: [ExtensionRepository] = []

    /// Providers offered by all loaded extensions (name -> info).
    @Published private(set) var providers: [ExtensionProvider] = []

    /// True while an install is under way.
    @Published var isInstalling = false

    /// Last install or engine error shown in the extensions screen.
    @Published var lastError: String?

    // MARK: Private state

    private let engine = Cs3Engine.shared
    private var engineStarted = false
    private var startTask: Task<Void, Error>?
    /// Plugins being uninstalled: a call already under way must not load them back.
    private var removedPaths: Set<String> = []
    private var loadedPaths: Set<String> = []
    private var eventRemovers: [() -> Void] = []
    private var webHandler: ExtensionWebHandler?

    // MARK: Storage

    private let fileManager = FileManager.default
    private let registryURL: URL
    private let repositoriesURL: URL

    private lazy var pluginsDir: URL = {
        let dir = supportDir.appendingPathComponent("plugins", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var supportDir: URL {
        let urls = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return urls[0].appendingPathComponent("cloudstream", isDirectory: true)
    }

    private init() {
        // Compute the directory inline: `supportDir` reads self, which is
        // not available until every stored property is initialized.
        let urls = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        let dir = urls[0].appendingPathComponent("cloudstream", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        registryURL = dir.appendingPathComponent("installed-extensions.json")
        repositoriesURL = dir.appendingPathComponent("repositories.json")
        loadRegistry()
        loadRepositories()
        installEventHandlers()
    }

    deinit {
        eventRemovers.forEach { $0() }
    }

    // MARK: Registry persistence

    struct InstalledExtension: Identifiable, Codable {
        let path: String
        var url: String?
        var name: String
        var version: Int
        var providerNames: [String]
        var installedAt: Date
        /// The plugin asked for a settings screen (`openSettings`); set when
        /// the engine loads it. Old registries lack the key, so decode soft.
        var hasSettings: Bool

        var id: String { path }

        init(path: String, url: String?, name: String, version: Int,
             providerNames: [String], installedAt: Date, hasSettings: Bool = false) {
            self.path = path
            self.url = url
            self.name = name
            self.version = version
            self.providerNames = providerNames
            self.installedAt = installedAt
            self.hasSettings = hasSettings
        }

        enum CodingKeys: String, CodingKey {
            case path, url, name, version, providerNames, installedAt, hasSettings
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            path = try container.decode(String.self, forKey: .path)
            url = try container.decodeIfPresent(String.self, forKey: .url)
            name = try container.decode(String.self, forKey: .name)
            version = try container.decode(Int.self, forKey: .version)
            providerNames = try container.decode([String].self, forKey: .providerNames)
            installedAt = try container.decode(Date.self, forKey: .installedAt)
            hasSettings = try container.decodeIfPresent(Bool.self, forKey: .hasSettings) ?? false
        }
    }

    private func loadRegistry() {
        guard let data = try? Data(contentsOf: registryURL) else { return }
        let decoded = try? JSONDecoder().decode([InstalledExtension].self, from: data)
        installed = decoded?.sorted { $0.installedAt > $1.installedAt } ?? []
    }

    private func saveRegistry() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(installed) {
            try? data.write(to: registryURL, options: .atomic)
        }
    }

    private func loadRepositories() {
        guard let data = try? Data(contentsOf: repositoriesURL) else { return }
        repositories = (try? JSONDecoder().decode([ExtensionRepository].self, from: data)) ?? []
    }

    private func saveRepositories() {
        if let data = try? JSONEncoder().encode(repositories) {
            try? data.write(to: repositoriesURL, options: .atomic)
        }
    }

    // MARK: Event handling

    private func installEventHandlers() {
        let remover = engine.addEventHandler { [weak self] event in
            guard let self else { return }
            guard let data = event.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let kind = json["event"] as? String else { return }

            switch kind {
            case "webRequest":
                self.handleWebRequest(json)
            case "repositoryAdded":
                let url = json["url"] as? String ?? ""
                let name = json["name"] as? String ?? url
                let iconUrl = json["iconUrl"] as? String
                self.addRepository(url: url, name: name, iconUrl: iconUrl)
            case "toast":
                // Extension toasts surface as a console note for now.
                let text = json["text"] as? String ?? ""
                NSLog("[cs3] toast: %@", text)
            case "ui":
                self.showScreen(from: json)
            case "uiClosed":
                self.screenEnded(from: json)
            case "popups":
                self.updateSupportPopups(from: json)
            case "restartRequested":
                self.reloadAfterRestart(from: json)
            default:
                break
            }
        }
        eventRemovers.append(remover)
    }

    // MARK: Extension screens

    /// Publishes an extension screen the engine reported (`ui` event): its
    /// windows render as a sheet; actions go back with `uiAction`.
    private func showScreen(from json: [String: Any]) {
        guard let screen = ExtensionUiScreen(event: json) else { return }
        Task { @MainActor in
            self.openSessionId = screen.id
            self.extensionScreen = screen
        }
    }

    /// The engine ended a screen (`uiClosed`): drop ours when it matches, and
    /// clear the extension's kept windows so its Support button follows.
    private func screenEnded(from json: [String: Any]) {
        guard let session = (json["session"] as? NSNumber)?.intValue else { return }
        let pluginPath = json["plugin"] as? String ?? ""
        Task { @MainActor in
            if self.openSessionId == session {
                self.openSessionId = nil
            }
            if self.extensionScreen?.id == session {
                self.extensionScreen = nil
            }
            if !pluginPath.isEmpty {
                self.supportPopups[pluginPath] = nil
            }
        }
    }

    /// The engine kept an extension's background windows for its Support
    /// button (`popups` event).
    private func updateSupportPopups(from json: [String: Any]) {
        let pluginPath = json["plugin"] as? String ?? ""
        let titles = json["titles"] as? [String] ?? []
        guard !pluginPath.isEmpty else { return }
        Task { @MainActor in
            if titles.isEmpty {
                self.supportPopups[pluginPath] = nil
            } else {
                self.supportPopups[pluginPath] = titles
            }
        }
    }

    /// An extension asked to restart itself (`restartRequested`): reload it,
    /// as the engine's spec says the app does.
    private func reloadAfterRestart(from json: [String: Any]) {
        let pluginPath = json["plugin"] as? String ?? ""
        guard !pluginPath.isEmpty else { return }
        Task { @MainActor in
            guard let target = self.installed.first(where: { $0.path == pluginPath }) else { return }
            await self.reload(target)
        }
    }

    /// Surfaces an engine failure in the extensions screen.
    func reportError(_ error: Error) {
        lastError = error.localizedDescription
    }

    /// Opens an extension's own settings screen; the sheet appears when the
    /// engine's `ui` event lands.
    func openSettings(for extension_: InstalledExtension) async throws {
        try await ensureEngineRunning()
        _ = try await engine.openSettings(path: extension_.path)
    }

    /// Opens an extension's kept background windows (its Support button).
    func openSupportPopups(for extension_: InstalledExtension) async throws {
        try await ensureEngineRunning()
        _ = try await engine.openPopups(path: extension_.path)
    }

    /// Applies one of the person's actions to a node of the open screen.
    func act(node: Int, action: String, value: Any?) async {
        guard let screen = extensionScreen else { return }
        _ = try? await engine.uiAction(session: screen.id, node: node, action: action, value: value)
    }

    /// Closes the top window as Back would: the extension hears it when its
    /// dialog is cancelable or listens for Back.
    func closeTopWindow() async {
        guard let screen = extensionScreen, let root = screen.topWindow?.root else { return }
        await act(node: root.id, action: "close", value: nil)
    }

    /// The person dismissed the sheet themselves (swipe, Close): close the
    /// session as Back would, unless the engine already ended it.
    func userDismissedScreen() async {
        guard let session = openSessionId else { return }
        openSessionId = nil
        if extensionScreen?.id == session {
            extensionScreen = nil
        }
        try? await engine.closeUi(session: session, force: false)
    }

    private func handleWebRequest(_ json: [String: Any]) {
        if webHandler == nil {
            webHandler = ExtensionWebHandler(engine: engine)
        }
        webHandler?.answer(json)
    }

    // MARK: Engine start

    /// Starts the engine in the background when extensions are installed.
    /// Called once from the app scene; failures stay silent here.
    func warmUp() async {
        guard !installed.isEmpty else { return }
        try? await ensureEngineRunning()
    }

    /// Starts the engine once and loads every installed plugin. Safe to call
    /// repeatedly; concurrent callers await one start.
    func ensureEngineRunning() async throws {
        if engineStarted { return }
        if let startTask {
            // Another caller started the engine; wait for it to finish.
            try await startTask.value
            return
        }
        let task = Task { @MainActor [weak self] () throws -> Void in
            guard let self else { return }
            _ = try await self.engine.hello()
            // Hand the engine the app's repositories before anything loads,
            // so plugins read the same list the app shows.
            let repositoryList: [[String: Any?]] = self.repositories.map { [
                "url": $0.url, "name": $0.name, "iconUrl": $0.iconUrl,
            ] }
            try? await self.engine.setRepositories(repositoryList)
            for extension_ in self.installed {
                guard !self.removedPaths.contains(extension_.path) else { continue }
                if let answer = try? await self.engine.loadPlugin(path: extension_.path, url: extension_.url) {
                    self.loadedPaths.insert(extension_.path)
                    self.recordLoadAnswer(path: extension_.path, json: answer)
                }
            }
            await self.refreshProviders()
            self.engineStarted = true
        }
        startTask = task
        do {
            try await task.value
            lastError = nil
        } catch {
            await MainActor.run {
                lastError = error.localizedDescription
            }
            startTask = nil
            throw error
        }
    }

    func refreshProviders() async {
        let list = (try? await engine.providers()) ?? []
        // Each provider entry names its plugin file (name without .cs3);
        // rebuild the installed plugin path from that key.
        var pluginKeyToPath: [String: String] = [:]
        for extension_ in installed {
            let key = URL(fileURLWithPath: extension_.path).deletingPathExtension().lastPathComponent
            pluginKeyToPath[key] = extension_.path
        }
        var all: [ExtensionProvider] = []
        for raw in list {
            let pluginKey = raw["plugin"] as? String
            let path = pluginKey.flatMap { pluginKeyToPath[$0] } ?? installed.first?.path ?? ""
            if let provider = ExtensionProvider(json: raw, pluginPath: path) {
                all.append(provider)
            }
        }
        providers = all
    }

    /// A provider matching `apiName`, whether an extension supplies it.
    func provider(named apiName: String) -> ExtensionProvider? {
        providers.first { $0.name == apiName }
    }

    func hasProvider(named apiName: String) -> Bool {
        provider(named: apiName) != nil
    }

    // MARK: Installing and removing

    /// Downloads a .cs3 file from `url` and installs it.
    func installFromURL(_ urlString: String) async throws {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw ExtensionStoreError.invalidURL
        }
        isInstalling = true
        defer { isInstalling = false }
        lastError = nil

        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ExtensionStoreError.downloadFailed(status: http.statusCode)
        }
        guard data.count > 8 else { throw ExtensionStoreError.emptyFile }

        let fileName = url.lastPathComponent.contains(".cs3")
            ? url.lastPathComponent
            : "extension-\(Int(Date().timeIntervalSince1970)).cs3"
        let safeName = fileName.replacingOccurrences(of: "/", with: "_")
        let destination = pluginsDir.appendingPathComponent(safeName)
        try data.write(to: destination, options: .atomic)

        try await installPlugin(at: destination.path, url: urlString)
    }

    /// Loads a plugin file and records it as installed.
    @discardableResult
    func installPlugin(at path: String, url: String?) async throws -> ExtensionLoadAnswer {
        try await ensureEngineRunning()
        let raw = try await engine.loadPlugin(path: path, url: url)
        guard let answer = ExtensionLoadAnswer(json: raw, pluginPath: path) else {
            throw ExtensionStoreError.loadFailed
        }

        loadedPaths.insert(path)
        recordLoadAnswer(path: path, json: raw)
        if let index = installed.firstIndex(where: { $0.path == path }) {
            installed[index].name = answer.pluginName
            installed[index].version = answer.version
            installed[index].providerNames = answer.providers.map { $0.name }
            installed[index].hasSettings = answer.hasSettings
        } else {
            installed.insert(
                InstalledExtension(
                    path: path,
                    url: url,
                    name: answer.pluginName,
                    version: answer.version,
                    providerNames: answer.providers.map { $0.name },
                    installedAt: Date(),
                    // The gear icon must show right after installing: the
                    // engine's answer carries it (a plugin's openSettings).
                    hasSettings: answer.hasSettings
                ),
                at: 0
            )
        }
        saveRegistry()
        await refreshProviders()
        return answer
    }

    /// Unloads and deletes an installed extension.
    func uninstall(_ extension_: InstalledExtension) async {
        removedPaths.insert(extension_.path)
        if engineStarted {
            try? await engine.unloadPlugin(path: extension_.path)
            loadedPaths.remove(extension_.path)
        }
        installed.removeAll { $0.path == extension_.path }
        saveRegistry()
        try? fileManager.removeItem(atPath: extension_.path)
        await refreshProviders()
    }

    /// Loads a plugin again after its file changed.
    func reload(_ extension_: InstalledExtension) async {
        if engineStarted {
            if let raw = try? await engine.reloadPlugin(path: extension_.path, url: extension_.url) {
                loadedPaths.insert(extension_.path)
                recordLoadAnswer(path: extension_.path, json: raw)
            }
        }
        await refreshProviders()
    }

    /// Keeps the registry's `hasSettings` in step with what the engine loaded
    /// (a plugin's `openSettings` decides whether the gear icon shows).
    private func recordLoadAnswer(path: String, json: [String: Any]) {
        guard let answer = ExtensionLoadAnswer(json: json, pluginPath: path),
              let index = installed.firstIndex(where: { $0.path == path }) else { return }
        if installed[index].hasSettings != answer.hasSettings {
            installed[index].hasSettings = answer.hasSettings
            saveRegistry()
        }
    }

    // MARK: Repositories

    func addRepository(url: String, name: String, iconUrl: String?) {
        guard !url.isEmpty, !repositories.contains(where: { $0.url == url }) else { return }
        repositories.append(ExtensionRepository(url: url, name: name, iconUrl: iconUrl))
        saveRepositories()
    }

    func removeRepository(_ repository: ExtensionRepository) {
        repositories.removeAll { $0.id == repository.id }
        saveRepositories()
    }

    /// Fetches a repository's extension list (repo.json format of CloudStream).
    /// CloudStream's current repo.json points at plugin lists through
    /// `pluginLists`; each list is a flat array of plugin objects or the
    /// older `{statuses: [...]}` shape. Repos carrying `statuses` directly
    /// parse as before, and a plugin-list URL pasted on its own works too.
    func extensions(in repository: ExtensionRepository) async throws -> [RepositoryExtension] {
        guard let url = URL(string: repository.url) else { throw ExtensionStoreError.invalidURL }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try? JSONSerialization.jsonObject(with: data)
        guard let decoded else { throw ExtensionStoreError.badRepository }

        var entries: [RepositoryExtension] = []
        if let json = decoded as? [String: Any] {
            entries = parseRepository(json, repository: repository)
            let pluginLists = json["pluginLists"] as? [String] ?? []
            for listUrl in pluginLists {
                guard let listURL = URL(string: listUrl) else { continue }
                let (listData, listResponse) = try await URLSession.shared.data(from: listURL)
                if let http = listResponse as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    continue
                }
                guard let listJson = try? JSONSerialization.jsonObject(with: listData) else { continue }
                if let plugins = listJson as? [[String: Any]] {
                    entries += plugins.compactMap { pluginEntry($0, statusId: 1, repository: repository) }
                } else if let listObject = listJson as? [String: Any] {
                    entries += parseRepository(listObject, repository: repository)
                }
            }
        } else if let plugins = decoded as? [[String: Any]] {
            // A plugin list (plugins.json) pasted directly in place of a repo.json.
            entries = plugins.compactMap { pluginEntry($0, statusId: 1, repository: repository) }
        }
        if entries.isEmpty { throw ExtensionStoreError.badRepository }
        return entries
    }

    /// Parses the repo.json statuses/plugins layout CloudStream uses.
    private func parseRepository(_ json: [String: Any], repository: ExtensionRepository) -> [RepositoryExtension] {
        var result: [RepositoryExtension] = []
        let statuses = json["statuses"] as? [[String: Any]] ?? []
        for status in statuses {
            let statusId = status["status"] as? Int ?? 1
            let plugins = status["plugins"] as? [[String: Any]] ?? []
            for plugin in plugins {
                if let entry = pluginEntry(plugin, statusId: statusId, repository: repository) {
                    result.append(entry)
                }
            }
        }
        return result
    }

    /// One plugin object of a repository or plugin list, in CloudStream's shape.
    private func pluginEntry(_ plugin: [String: Any], statusId: Int, repository: ExtensionRepository) -> RepositoryExtension? {
        guard let name = plugin["name"] as? String,
              let urlString = plugin["url"] as? String else { return nil }
        return RepositoryExtension(
            name: name,
            internalName: plugin["internalName"] as? String ?? name,
            url: urlString,
            descriptionText: plugin["description"] as? String ?? "",
            version: plugin["version"] as? Int ?? 1,
            apiVersion: plugin["apiVersion"] as? Int ?? 1,
            authors: plugin["authors"] as? [String] ?? [],
            language: plugin["language"] as? String ?? "",
            tvTypes: plugin["tvTypes"] as? [String] ?? [],
            status: plugin["status"] as? Int ?? statusId,
            repositoryName: repository.name,
            repositoryIconUrl: repository.iconUrl
        )
    }

    // MARK: Provider calls for the rest of the app

    func mainPage(provider: ExtensionProvider, page: Int, section: String?) async throws -> ExtensionMainPage {
        try await ensureEngineRunning()
        let raw = try await engine.mainPage(
            provider: provider.name, page: page, section: section, plugin: provider.pluginPath
        )
        return ExtensionMainPage(json: raw)
    }

    func search(provider: ExtensionProvider, query: String, page: Int) async throws -> ExtensionSearchPage {
        try await ensureEngineRunning()
        let raw = try await engine.search(
            provider: provider.name, query: query, page: page, plugin: provider.pluginPath
        )
        return ExtensionSearchPage(json: raw)
    }

    func load(provider: ExtensionProvider, url: String) async throws -> ExtensionLoadResult {
        try await ensureEngineRunning()
        let raw = try await engine.load(provider: provider.name, url: url, plugin: provider.pluginPath)
        guard let result = ExtensionLoadResult(json: raw) else {
            throw ExtensionStoreError.loadFailed
        }
        return result
    }

    func loadLinks(provider: ExtensionProvider, data: String, timeoutMs: Int = 30000) async throws -> ExtensionLinksResult {
        try await ensureEngineRunning()
        let raw = try await engine.loadLinks(
            provider: provider.name, data: data, timeoutMs: timeoutMs, plugin: provider.pluginPath
        )
        return ExtensionLinksResult(json: raw)
    }

    // MARK: Gateway helpers for the app's view models

    /// Searches every active extension provider and returns cards shaped like
    /// the app's own ones. Failures are skipped: one broken extension must
    /// never hide the others' results.
    func searchAll(query: String) async -> [HomeViewModel.UICard] {
        let active = providers.filter { !$0.name.isEmpty }
        guard !active.isEmpty else { return [] }
        let results = await withTaskGroup(of: [HomeViewModel.UICard].self) { group in
            for provider in active {
                group.addTask { [weak self] in
                    guard let self else { return [] }
                    guard let page = try? await self.search(provider: provider, query: query, page: 1) else {
                        return []
                    }
                    return page.items.map { item in
                        HomeViewModel.UICard(
                            id: "\(item.apiName)-\(item.url)",
                            name: item.name,
                            url: item.url,
                            apiName: item.apiName,
                            posterUrl: item.posterUrl,
                            typeInternalId: item.typeInternalId,
                            qualityLabel: item.qualityLabel,
                            scoreLabel: item.scoreLabel
                        )
                    }
                }
            }
            return await group.reduce([], +)
        }
        return results
    }

    /// Main pages of every provider that has one, as extra home rows.
    func homeRows() async -> [HomeViewModel.HomeRowData] {
        let active = providers.filter { $0.hasMainPage }
        guard !active.isEmpty else { return [] }
        let rows = await withTaskGroup(of: [HomeViewModel.HomeRowData].self) { group in
            for provider in active {
                let sections: [String?] = provider.sections.isEmpty ? [nil] : provider.sections.map { Optional($0) }
                for section in sections {
                    group.addTask { [weak self] in
                        guard let self else { return [] }
                        guard let page = try? await self.mainPage(provider: provider, page: 1, section: section) else {
                            return []
                        }
                        return page.sections.map { section in
                            let cards = section.items.map { item in
                                HomeViewModel.UICard(
                                    id: "\(item.apiName)-\(item.url)",
                                    name: item.name,
                                    url: item.url,
                                    apiName: item.apiName,
                                    posterUrl: item.posterUrl,
                                    typeInternalId: item.typeInternalId,
                                    qualityLabel: item.qualityLabel,
                                    scoreLabel: item.scoreLabel
                                )
                            }
                            let rowTitle = section.name.isEmpty ? provider.name : section.name
                            return HomeViewModel.HomeRowData(
                                id: "ext-\(provider.name)-\(rowTitle)",
                                title: rowTitle,
                                apiName: provider.name,
                                cards: cards
                            )
                        }
                    }
                }
            }
            return await group.reduce([], +)
        }
        return rows
    }

    /// Loads a title through its extension provider.
    func loadResult(url: String, apiName: String) async throws -> ExtensionLoadResult {
        guard let provider = provider(named: apiName) else {
            throw ExtensionStoreError.providerMissing(apiName)
        }
        return try await load(provider: provider, url: url)
    }

    /// Resolves playable links through the extension provider.
    func loadLinksFor(apiName: String, data: String) async throws -> ExtensionLinksResult {
        guard let provider = provider(named: apiName) else {
            throw ExtensionStoreError.providerMissing(apiName)
        }
        return try await loadLinks(provider: provider, data: data)
    }
}

enum ExtensionStoreError: LocalizedError {
    case invalidURL
    case downloadFailed(status: Int)
    case emptyFile
    case loadFailed
    case badRepository
    /// A provider call named an apiName no loaded extension offers.
    case providerMissing(String)
    /// The extension resolved links but reported its own failure.
    case linksFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "That is not a valid http(s) URL"
        case .downloadFailed(let status):
            return "The download failed (HTTP \(status))"
        case .emptyFile:
            return "The downloaded file was empty"
        case .loadFailed:
            return "The extension could not be loaded"
        case .badRepository:
            return "That URL is not a CloudStream extension repository"
        case .providerMissing(let name):
            return name.isEmpty
                ? "The extension provider is not loaded"
                : "The extension provider \"\(name)\" is not loaded"
        case .linksFailed(let message):
            return message
        }
    }
}
