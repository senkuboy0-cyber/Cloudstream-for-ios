import Foundation
import WebKit

/// Answers the engine's `webRequest` events with WKWebView:
/// - `solve`: a bot check to clear — loads the page hidden, collects the
///   cookies it sets and the page user agent, and hands both back;
/// - `fetch`: a request a site takes only from inside one of its pages —
///   sends it from a page on the same origin with JS `fetch`;
/// - `resolve`: CloudStream's WebViewResolver — loads a page hidden, reports
///   each request it makes (`webCaptured`), runs the extension's script
///   (`webScript`), and answers once done.
///
/// Ported from SkyStream's CloudStreamWeb / challenge_browser flow, on the
/// WKWebView the iOS app uses for all its web work.
final class ExtensionWebHandler: NSObject {
    private let engine: Cs3Engine

    init(engine: Cs3Engine) {
        self.engine = engine
        super.init()
    }

    /// Answers one `webRequest` event. Never throws: a failed answer means
    /// the engine sees an empty response, like a browser that could not.
    func answer(_ event: [String: Any]) {
        guard let rid = (event["rid"] as? NSNumber)?.intValue else { return }
        let urlString = event["url"] as? String ?? ""

        switch event["op"] as? String {
        case "fetch":
            answerFetch(rid: rid, event: event, urlString: urlString)
        case "resolve":
            answerResolve(rid: rid, event: event, urlString: urlString)
        case "page", "navigate", "closePage":
            // Extension screens' own pages are not rendered yet; the
            // protocol needs no answer for these ops.
            break
        case "eval":
            // An eval always expects an answer; without a rendered page it
            // answers empty.
            Task { try? await self.engine.webAnswer(rid: rid, answer: ["result": ""]) }
        default:
            // Everything else (the default) is a bot check to solve.
            answerSolve(rid: rid, urlString: urlString)
        }
    }

    // MARK: Solve

    private func answerSolve(rid: Int, urlString: String) {
        guard let url = URL(string: urlString) else {
            Task { try? await self.engine.webReply(rid: rid, cookies: nil, userAgent: nil, earned: nil) }
            return
        }
        let solver = ChallengeWebView(url: url) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let clearance):
                Task {
                    try? await self.engine.webReply(
                        rid: rid,
                        cookies: clearance.cookies,
                        userAgent: clearance.userAgent,
                        earned: true
                    )
                }
            case .failure:
                Task {
                    try? await self.engine.webReply(rid: rid, cookies: nil, userAgent: nil, earned: nil)
                }
            }
        }
        solver.run()
    }

    // MARK: Fetch

    private func answerFetch(rid: Int, event: [String: Any], urlString: String) {
        guard let url = URL(string: urlString) else {
            Task { try? await self.engine.webAnswer(rid: rid, answer: [:]) }
            return
        }
        let method = event["method"] as? String ?? "GET"
        let headers = textMap(event["headers"])
        let body = event["body"] as? String

        let fetcher = PageFetcher(url: url, method: method, headers: headers, body: body) { [weak self] reply in
            guard let self else { return }
            guard let reply else {
                Task { try? await self.engine.webAnswer(rid: rid, answer: [:]) }
                return
            }
            Task {
                try? await self.engine.webAnswer(rid: rid, answer: [
                    "status": reply.status,
                    "url": reply.url,
                    "headers": reply.headers,
                    "body": reply.body,
                ])
            }
        }
        fetcher.run()
    }

    // MARK: Resolve (WebViewResolver)

    private func answerResolve(rid: Int, event: [String: Any], urlString: String) {
        guard let url = URL(string: urlString) else {
            Task { try? await self.engine.webAnswer(rid: rid, answer: [:]) }
            return
        }
        let headers = textMap(event["headers"])
        let script = event["script"] as? String
        let timeoutMs = (event["timeoutMs"] as? NSNumber)?.intValue ?? 60000

        let resolver = PageResolver(
            url: url,
            headers: headers,
            script: script,
            timeoutMs: timeoutMs,
            onRequest: { [weak self] request in
                let captured = try? await self?.engine.webCaptured(
                    rid: rid, url: request.url?.absoluteString ?? "", method: request.httpMethod
                )
                return captured ?? false
            },
            onScriptResult: { [weak self] result in
                try? await self?.engine.webScript(rid: rid, result: result)
            },
            onFinish: { [weak self] in
                Task { try? await self?.engine.webAnswer(rid: rid, answer: [:]) }
            }
        )
        resolver.run()
    }

    private func textMap(_ value: Any?) -> [String: String] {
        guard let dict = value as? [String: Any] else { return [:] }
        return dict.reduce(into: [:]) { result, entry in
            result[entry.key] = "\(entry.value)"
        }
    }
}

// MARK: - ChallengeWebView (solve)

/// Loads a page hidden until it settles, then reports the cookies it set and
/// its user agent. A Cloudflare or similar check usually answers itself while
/// the page runs.
final class ChallengeWebView: NSObject, WKNavigationDelegate {
    struct Clearance {
        let cookies: [String: String]
        let userAgent: String
    }

    private let url: URL
    private let completion: (Result<Clearance, Error>) -> Void
    private var webView: WKWebView?
    private var settleTimer: Timer?
    private var lastCookieCount = 0
    private var stableCount = 0
    private var finished = false

    init(url: URL, completion: @escaping (Result<Clearance, Error>) -> Void) {
        self.url = url
        self.completion = completion
        super.init()
    }

    func run() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        webView = view

        let request = URLRequest(url: url, timeoutInterval: 30)
        view.load(request)
        scheduleSettleCheck()
    }

    /// Finishes once the cookie set stops changing for three checks (1.2 s).
    private func scheduleSettleCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, let view = self.webView else { return }
            // WKWebView keeps its own cookie store, not HTTPCookieStorage.
            view.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                let count = cookies.count
                if count == self.lastCookieCount {
                    self.stableCount += 1
                } else {
                    self.stableCount = 0
                    self.lastCookieCount = count
                }
                if self.stableCount >= 3 {
                    self.finish()
                } else {
                    self.scheduleSettleCheck()
                }
            }
        }
    }

    private func finish() {
        settleTimer?.invalidate()
        settleTimer = nil
        guard let view = webView, !finished else { return }
        finished = true
        view.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            let jar = cookies.reduce(into: [:]) { result, cookie in
                result[cookie.name] = cookie.value
            }
            view.evaluateJavaScript("navigator.userAgent") { [weak self] value, _ in
                let agent = value as? String ?? WKWebViewResolverBridge.webViewUserAgent
                let clearance = Clearance(cookies: jar, userAgent: agent)
                self?.completion(.success(clearance))
                self?.webView = nil
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        scheduleSettleCheck()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !finished else { return }
        finished = true
        completion(.failure(error))
        self.webView = nil
    }
}

// MARK: - PageFetcher (fetch)

/// Sends one request from inside a page on the site, with JS `fetch`, so the
/// request carries a browser context and its cookies.
final class PageFetcher: NSObject, WKNavigationDelegate {
    struct Reply {
        let status: Int
        let url: String
        let headers: [String: String]
        let body: String
    }

    private let url: URL
    private let method: String
    private let headers: [String: String]
    private let body: String?
    private let completion: (Reply?) -> Void
    private var done = false

    init(url: URL, method: String, headers: [String: String], body: String?, completion: @escaping (Reply?) -> Void) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.completion = completion
        super.init()
    }

    func run() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self

        // A page on the same origin first, so the fetch is same-origin.
        var origin = URLComponents(url: url, resolvingAgainstBaseURL: false)
        origin?.path = "/"
        origin?.query = nil
        let request = URLRequest(url: origin?.url ?? url, timeoutInterval: 30)
        view.load(request)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !done else { return }
        done = true

        // One `fetch` with response details; body read as text. Arguments are
        // built explicitly: callAsyncJavaScript requires JSON-compatible values.
        var arguments: [String: Any] = [
            "target": url.absoluteString,
            "method": method,
            "headers": headers,
        ]
        if let body {
            arguments["requestBody"] = body
        }

        webView.callAsyncJavaScript(
            PageFetcher.fetchScript,
            arguments: arguments,
            in: nil,
            in: .page
        ) { [weak self] value in
            guard let self else { return }
            guard let result = value as? [String: Any] else {
                self.completion(nil)
                return
            }
            let reply = Reply(
                status: (result["status"] as? NSNumber)?.intValue ?? 0,
                url: result["url"] as? String ?? self.url.absoluteString,
                headers: result["headers"] as? [String: String] ?? [:],
                body: result["body"] as? String ?? ""
            )
            self.completion(reply)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !done else { return }
        done = true
        completion(nil)
    }
}

private extension PageFetcher {
    /// The in-page fetch snippet.
    static let fetchScript = """
    async (target, method, headers, requestBody) => {
      try {
        const init = { method: method, headers: headers, credentials: 'include' };
        if (requestBody && method !== 'GET' && method !== 'HEAD') init.body = requestBody;
        const response = await fetch(target, init);
        const text = await response.text();
        const headerObj = {};
        response.headers.forEach((value, key) => { headerObj[key] = value; });
        return { status: response.status, url: response.url, headers: headerObj, body: text };
      } catch (error) {
        return { status: 0, url: '', headers: {}, body: '' };
      }
    }
    """
}

// MARK: - PageResolver (resolve)

/// Loads a page hidden and reports each request it makes until the engine has
/// what it needed; then runs the extension's script and finishes.
final class PageResolver: NSObject, WKNavigationDelegate {
    private let url: URL
    private let headers: [String: String]
    private let script: String?
    private let timeoutMs: Int
    private let onRequest: (URLRequest) async -> Bool
    private let onScriptResult: (String) async -> Void
    private let onFinish: () -> Void

    private var webView: WKWebView?
    private var finished = false
    private var captureDone = false

    init(
        url: URL,
        headers: [String: String],
        script: String?,
        timeoutMs: Int,
        onRequest: @escaping (URLRequest) async -> Bool,
        onScriptResult: @escaping (String) async -> Void,
        onFinish: @escaping () -> Void
    ) {
        self.url = url
        self.headers = headers
        self.script = script
        self.timeoutMs = timeoutMs
        self.onRequest = onRequest
        self.onScriptResult = onScriptResult
        self.onFinish = onFinish
        super.init()
    }

    func run() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        webView = view

        var request = URLRequest(url: url, timeoutInterval: 30)
        if let agent = headers["User-Agent"] ?? headers["user-agent"] {
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
        }
        if let referer = headers["Referer"] ?? headers["referer"] {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        view.load(request)

        // Hard stop after the engine's timeout, with a small margin.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(timeoutMs + 5000)) { [weak self] in
            self?.finish()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let requestUrl = navigationAction.request.url, requestUrl.host != nil {
            let method = navigationAction.request.httpMethod ?? "GET"
            Task.detached { [weak self] in
                guard let self else { return }
                let done = await self.onRequest(URLRequest(url: requestUrl))
                if done {
                    await MainActor.run {
                        self.captureDone = true
                        self.runScript()
                    }
                }
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // No capture callback: let the page run; the engine ends the resolve
        // through `webCaptured` when one of its patterns matched, or the
        // timeout finishes it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, !self.captureDone else { return }
            self.runScript()
        }
    }

    private func runScript() {
        guard let view = webView, !finished else {
            finish()
            return
        }
        guard let script, !script.isEmpty else {
            finish()
            return
        }
        view.evaluateJavaScript(script) { [weak self] value, _ in
            guard let self else { return }
            let result: String
            if let value {
                if let text = value as? String {
                    result = text
                } else if let data = try? JSONSerialization.data(withJSONObject: [value]),
                          let text = String(data: data, encoding: .utf8) {
                    // Arrays and objects arrive JSON-encoded, without the outer object.
                    result = String(text.dropFirst().dropLast())
                } else {
                    result = "\(value)"
                }
            } else {
                result = "null"
            }
            Task {
                await self.onScriptResult(result)
                await MainActor.run { self.finish() }
            }
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        webView?.stopLoading()
        webView = nil
        onFinish()
    }
}
