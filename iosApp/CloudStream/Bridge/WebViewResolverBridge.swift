import Foundation
import SwiftUI
import WebKit
import Shared

/// WKWebView implementation of the Kotlin WebViewResolverHandler interface.
///
/// Port of the Android WebViewResolver: a headless WKWebView loads the
/// challenge page (Cloudflare / DDoS-Guard / captcha), waits for it to be
/// solved, then hands back:
///   - the URL matching the intercept pattern (e.g. the real stream URL),
///   - any URLs matching additional patterns,
///   - all cookies captured (synced to NSHTTPCookieStorage so NSURLSession /
///     the Ktor Darwin engine sends them automatically),
///   - the WebView user agent.
final class WKWebViewResolverBridge: NSObject, WebViewResolverHandler {
    static let webViewUserAgent: String = {
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/140.0.0.0 Mobile/15E148 Safari/604.1"
    }()

    /// Keeps active resolver sessions alive until they finish.
    private static var activeSessions: [ResolverSession] = []

    func resolve(
        url: String,
        interceptPattern: String,
        additionalPatternsJson: String,
        userAgent: String?,
        script: String?,
        headersJson: String,
        method: String,
        referer: String?,
        timeoutMs: Int64,
        completionHandler: @escaping (WebViewResolution?, Error?) -> Void
    ) {
        let additionalPatterns = Self.decodeStringArray(additionalPatternsJson)
        let headers = Self.decodeStringDictionary(headersJson)
        let timeout = max(5.0, Double(timeoutMs) / 1000.0)

        DispatchQueue.main.async {
            var registeredSession: ResolverSession?
            let session = ResolverSession(
                url: url,
                interceptPattern: interceptPattern,
                additionalPatterns: additionalPatterns,
                userAgent: userAgent,
                script: script,
                headers: headers,
                referer: referer,
                timeout: timeout
            ) { resolution in
                if let registered = registeredSession {
                    Self.activeSessions.removeAll { $0 === registered }
                }
                completionHandler(resolution, nil)
            }
            registeredSession = session
            Self.activeSessions.append(session)
            session.start()
        }
    }

    // MARK: - JSON helpers

    static func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return []
        }
        return array
    }

    static func decodeStringDictionary(_ json: String) -> [String: String] {
        guard let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return [:]
        }
        return dict
    }
}

/// One headless WKWebView resolution attempt.
final class ResolverSession: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private let interceptRegex: NSRegularExpression?
    private let additionalRegexes: [NSRegularExpression]
    private let timeout: TimeInterval
    private var script: String?
    private let completion: (WebViewResolution?) -> Void

    private var interceptedUrl: String?
    private var matchedUrls: [String] = []
    private var finished = false
    private var completionDone = false
    private var timer: DispatchSourceTimer?
    private let cookieBox = CookieBox()

    init(
        url: String,
        interceptPattern: String,
        additionalPatterns: [String],
        userAgent: String?,
        script: String?,
        headers: [String: String],
        referer: String?,
        timeout: TimeInterval,
        completion: @escaping (WebViewResolution?) -> Void
    ) {
        self.interceptRegex = try? NSRegularExpression(pattern: interceptPattern)
        self.additionalRegexes = additionalPatterns.compactMap { try? NSRegularExpression(pattern: $0) }
        self.timeout = timeout
        self.script = script
        self.completion = completion

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.default()

        self.webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: configuration)
        super.init()

        webView.isHidden = true
        webView.customUserAgent = userAgent ?? WKWebViewResolverBridge.webViewUserAgent
        webView.navigationDelegate = self

        if let target = URL(string: url) {
            let request = NSMutableURLRequest(url: target)
            headers.forEach { key, value in
                request.setValue(value, forHTTPHeaderField: key)
            }
            if let referer {
                request.setValue(referer, forHTTPHeaderField: "Referer")
            }
            pendingRequest = request as URLRequest
        }
    }

    private var pendingRequest: URLRequest?

    func start() {
        guard let request = pendingRequest else {
            finish(success: false)
            return
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { [weak self] in
            self?.finish(success: false)
        }
        timer.resume()
        self.timer = timer

        webView.load(request)

        if let script {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                _ = self?.script
                self?.webView.evaluateJavaScript(script) { _, _ in }
            }
        }
    }

    private func matches(_ regex: NSRegularExpression?, _ candidate: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(candidate.startIndex..., in: candidate)
        return regex.firstMatch(in: candidate, range: range) != nil
    }

    private func finish(success: Bool) {
        if finished { return }
        finished = true
        timer?.cancel()
        webView.stopLoading()

        let successRef = success
        // Harvest every cookie the WebView store holds (async API) and mirror
        // them into NSHTTPCookieStorage so NSURLSession-based requests reuse them.
        DispatchQueue.global(qos: .userInitiated).async {
            let semaphore = DispatchSemaphore(value: 0)
            self.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                var dict: [String: String] = [:]
                for cookie in cookies {
                    dict[cookie.name] = cookie.value
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                DispatchQueue.main.async {
                    self.cookieBox.update(dict)
                    semaphore.signal()
                }
            }
            _ = semaphore.wait(timeout: .now() + 5)
            DispatchQueue.main.async {
                self.complete(success: successRef)
            }
        }
    }

    private func complete(success: Bool) {
        if completionDone { return }
        completionDone = true
        webView.navigationDelegate = nil

        let resolution = WebViewResolution(
            interceptedUrl: success ? interceptedUrl : nil,
            matchedUrls: matchedUrls,
            cookiesJson: cookieBox.json,
            userAgent: webView.customUserAgent
        )
        completion(resolution)
    }

    // MARK: WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let requestUrl = navigationAction.request.url?.absoluteString else {
            decisionHandler(.allow)
            return
        }

        if matches(interceptRegex, requestUrl) {
            interceptedUrl = requestUrl
            decisionHandler(.cancel)
            finish(success: true)
            return
        }

        if additionalRegexes.contains(where: { matches($0, requestUrl) }) && !matchedUrls.contains(requestUrl) {
            matchedUrls.append(requestUrl)
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        // Keep waiting; the timeout decides the outcome.
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // Keep waiting; the timeout decides the outcome.
    }
}

/// Thread-safe cookie dictionary holder.
final class CookieBox {
    private let lock = NSLock()
    private var cookies: [String: String] = [:]

    func update(_ cookies: [String: String]) {
        lock.lock()
        self.cookies.merge(cookies) { _, new in new }
        lock.unlock()
    }

    func snapshot() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return cookies
    }

    var json: String {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? JSONSerialization.data(withJSONObject: cookies),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}

/// Visible in-app browser screen backed by WKWebView (port of WebviewFragment).
struct WebViewScreen: UIViewRepresentable {
    let url: URL
    @Binding var title: String

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebViewScreen

        init(_ parent: WebViewScreen) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.title = webView.title ?? webView.url?.host ?? ""
        }
    }
}
