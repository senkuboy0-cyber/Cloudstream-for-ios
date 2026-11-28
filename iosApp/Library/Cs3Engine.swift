import Foundation

/// Swift client for the CS3 engine: runs CloudStream (.cs3) extensions in the
/// embedded OpenJDK Zero VM and speaks the JSON protocol with it (see
/// docs/EXTENSIONS.md). One engine per app; requests are matched by id, and
/// answers may arrive out of order because the engine handles them
/// concurrently.
final class Cs3Engine {
    enum EngineError: LocalizedError {
        case stopped
        case engineFailure(type: String, message: String)

        var errorDescription: String? {
            switch self {
            case .stopped:
                return "The extension engine was disposed"
            case .engineFailure(let type, let message):
                return "\(type): \(message)"
            }
        }
    }

    static let shared = Cs3Engine()

    /// Application Support directory holding converted plugin code and plugin settings.
    let dataDir: String

    private let host = Cs3JvmHost.shared()
    private let queue = DispatchQueue(label: "cs3.engine.protocol")
    private var pending: [Int: CheckedContinuation<String, any Error>] = [:]
    private var eventHandlers: [EventClosures] = []
    private var nextId = 0
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("cloudstream-engine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dataDir = dir.path

        host.eventHandler = { [weak self] event in
            self?.handleEvent(event)
        }
    }

    // MARK: Event routing

    /// Identity wrapper: closures cannot be compared, so handlers are stored
    /// as objects and removed by identity.
    private final class EventClosures {
        let handler: (String) -> Void

        init(_ handler: @escaping (String) -> Void) {
            self.handler = handler
        }
    }

    /// Registers a handler for unprompted engine events. Returns a remover.
    @discardableResult
    func addEventHandler(_ handler: @escaping (String) -> Void) -> () -> Void {
        let wrapper = EventClosures(handler)
        queue.sync {
            eventHandlers.append(wrapper)
        }
        return { [weak self] in
            self?.removeEventHandler(wrapper)
        }
    }

    private func removeEventHandler(_ wrapper: EventClosures) {
        queue.sync {
            eventHandlers.removeAll { $0 === wrapper }
        }
    }

    private func handleEvent(_ event: String) {
        let handlers: [EventClosures] = queue.sync { eventHandlers }
        for wrapper in handlers {
            wrapper.handler(event)
        }
    }

    // MARK: Requests

    /// Sends one request; returns its `result` object, or throws
    /// `EngineError.engineFailure` when the answer carries an error.
    func call(method: String, params: [String: Any?] = [:]) async throws -> [String: Any] {
        let id = queue.sync {
            nextId += 1
            return nextId
        }

        var body: [String: Any] = ["id": id, "method": method]
        // compactMapValues unwraps the optionals so JSONSerialization sees
        // plain Foundation values.
        let cleaned = params.compactMapValues { $0 }
        if !cleaned.isEmpty {
            body["params"] = cleaned
        }

        let request = try JSONSerialization.data(withJSONObject: body)
        guard let requestString = String(data: request, encoding: .utf8) else {
            throw EngineError.stopped
        }

        let raw: String = try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: EngineError.stopped)
                    return
                }
                self.pending[id] = continuation
                self.host.submitRequest(requestString, dataDir: self.dataDir) { [weak self] response in
                    let text = response ?? ""
                    guard let self else { return }
                    self.queue.async {
                        guard let pendingContinuation = self.pending.removeValue(forKey: id) else { return }
                        pendingContinuation.resume(returning: text)
                    }
                }
            }
        }

        guard let data = raw.data(using: .utf8),
              let response = try? decoder.decode([String: AnyJSON].self, from: data) else {
            throw EngineError.engineFailure(type: "ProtocolError", message: "unparsable engine response")
        }

        if let error = response["error"] {
            let obj = error.objectValue ?? [:]
            throw EngineError.engineFailure(
                type: obj["type"] as? String ?? "EngineError",
                message: obj["message"] as? String ?? "unknown engine error"
            )
        }

        // Object results pass through; arrays and scalars arrive wrapped in
        // {"value": …}, like the Dart client.
        if let result = response["result"] {
            if let object = result.objectValue {
                return object
            }
            return ["value": result.anyValue]
        }
        return [:]
    }

    // MARK: Typed protocol methods

    func hello() async throws -> [String: Any] {
        try await call(method: "hello")
    }

    /// Loads the plugin at `path`. `url` is where it was downloaded from.
    func loadPlugin(path: String, url: String?) async throws -> [String: Any] {
        try await call(method: "loadPlugin", params: ["path": path, "url": url])
    }

    func unloadPlugin(path: String) async throws {
        _ = try await call(method: "unloadPlugin", params: ["path": path])
    }

    func reloadPlugin(path: String, url: String?) async throws -> [String: Any] {
        try await call(method: "reloadPlugin", params: ["path": path, "url": url])
    }

    func providers() async throws -> [[String: Any]] {
        let result = try await call(method: "providers")
        return result["value"] as? [[String: Any]] ?? []
    }

    func mainPage(provider: String, page: Int, section: String?, plugin: String) async throws -> [String: Any] {
        try await call(method: "mainPage", params: [
            "provider": provider, "page": page, "section": section, "plugin": plugin,
        ])
    }

    func search(provider: String, query: String, page: Int, plugin: String) async throws -> [String: Any] {
        try await call(method: "search", params: [
            "provider": provider, "query": query, "page": page, "plugin": plugin,
        ])
    }

    func load(provider: String, url: String, plugin: String) async throws -> [String: Any] {
        try await call(method: "load", params: ["provider": provider, "url": url, "plugin": plugin])
    }

    func loadLinks(provider: String, data: String, timeoutMs: Int, plugin: String) async throws -> [String: Any] {
        try await call(method: "loadLinks", params: [
            "provider": provider, "data": data, "timeoutMs": timeoutMs, "plugin": plugin,
        ])
    }

    /// The app's repository list plugins read through RepositoryManager.
    func setRepositories(_ repositories: [[String: Any?]]) async throws {
        _ = try await call(method: "setRepositories", params: ["repositories": repositories])
    }

    func setLanguage(_ language: String) async throws {
        _ = try await call(method: "setLanguage", params: ["language": language])
    }

    /// Bot-check clearances handed to the engine: each {site, cookies, userAgent}.
    func setClearances(_ sites: [[String: Any?]], moves: [String: String]) async throws {
        _ = try await call(method: "setClearances", params: ["sites": sites, "moves": moves])
    }

    /// Answers a `webRequest` solve: the clearance it earned, or none.
    func webReply(rid: Int, cookies: [String: String]?, userAgent: String?, earned: Bool?) async throws {
        _ = try await call(method: "webReply", params: [
            "rid": rid, "cookies": cookies, "userAgent": userAgent, "earned": earned,
        ])
    }

    /// Answers a `webRequest` fetch/resolve/eval/navigate/closePage.
    func webAnswer(rid: Int, answer: [String: Any?]) async throws {
        var params = answer
        params["rid"] = rid
        _ = try await call(method: "webReply", params: params)
    }

    /// Reports a request a resolve's page made. True when the engine has what it needed.
    @discardableResult
    func webCaptured(rid: Int, url: String, method: String?) async throws -> Bool {
        let result = try await call(method: "webCaptured", params: ["rid": rid, "url": url, "method": method])
        return result["value"] as? Bool == true
    }

    func webScript(rid: Int, result: String) async throws {
        _ = try await call(method: "webScript", params: ["rid": rid, "result": result])
    }

    /// Reports what an extension screen's page did.
    func webPage(rid: Int, type: String, fields: [String: Any?]) async throws -> [String: Any] {
        var params = fields
        params["rid"] = rid
        params["type"] = type
        return try await call(method: "webPage", params: params)
    }

    /// Closes an extension screen's windows, top first, as Back would.
    func closeUi(session: Int, force: Bool) async throws {
        _ = try await call(method: "closeUi", params: ["session": session, "force": force])
    }

    /// Opens an extension's own settings screen; answers `{session}` once a
    /// window shows (the screen itself arrives through `ui` events).
    func openSettings(path: String) async throws -> Int {
        let result = try await call(method: "openSettings", params: ["path": path])
        return (result["session"] as? NSNumber)?.intValue ?? ((result["session"] as? Int) ?? -1)
    }

    /// Opens the windows an extension left in the background (its Support
    /// button); answers `{session}` once they are published.
    func openPopups(path: String) async throws -> Int {
        let result = try await call(method: "openPopups", params: ["path": path])
        return (result["session"] as? NSNumber)?.intValue ?? ((result["session"] as? Int) ?? -1)
    }

    /// Applies a person's action to a node of an extension screen.
    func uiAction(session: Int, node: Int, action: String, value: Any?) async throws -> [String: Any] {
        try await call(method: "uiAction", params: [
            "session": session, "node": node, "action": action, "value": value,
        ])
    }
}

/// Minimal JSON value wrapper used for decoding engine responses.
enum AnyJSON: Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([AnyJSON])
    case object([String: AnyJSON])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([AnyJSON].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: AnyJSON].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    var objectValue: [String: Any]? {
        guard case .object(let object) = self else { return nil }
        return object.mapValues { $0.anyValue }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var anyValue: Any? {
        switch self {
        case .null: return nil
        case .bool(let value): return value
        case .int(let value): return value
        case .double(let value): return value
        case .string(let value): return value
        case .array(let values): return values.map { $0.anyValue }
        case .object(let object): return object.mapValues { $0.anyValue }
        }
    }
}
