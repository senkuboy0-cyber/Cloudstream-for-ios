import Foundation
import WebKit
import UIKit

/// The app's browser side of the engine's page protocol: every WebView an
/// extension screen shows opens here as a real WKWebView, and its events go
/// back to the engine through the `webPage` method (see RemoteWebViewHost in
/// the engine).
///
/// The flow per page:
/// - `webRequest {op: page, rid, session, node, url, headers, userAgent,
///   interfaces, answering}` — create the browser; the extension screen's
///   renderer embeds it at that node;
/// - `webRequest {op: navigate, rid, url, headers}` — load again;
/// - `webRequest {op: eval, rid, page, script}` — run JS, answer `{result}`;
/// - `webRequest {op: closePage, rid}` — dispose;
/// - events sent back: `started`, `finished`, `failed`, `request`, `message`
///   (a JavaScript interface call), `call` (one that answers), `dialog`
///   (the page's own alert/confirm/prompt) and `closed`.
///
/// Ported from SkyStream's page flow (Phase 7c), on the WKWebView the app
/// already uses for its web work.
@MainActor
final class ExtensionPageCoordinator: NSObject, ObservableObject {
    static let shared = ExtensionPageCoordinator()

    /// Open pages by their `rid`, and by the screen node they render at.
    private var pagesByRid: [Int: RemotePage] = [:]
    private var pagesByNode: [String: RemotePage] = [:]  // "session/node"

    private let engine: Cs3Engine

    private init(engine: Cs3Engine = .shared) {
        self.engine = engine
        super.init()
    }

    /// The page an extension screen's renderer should embed at `node`, if any.
    func page(in session: Int, at node: Int) -> RemotePage? {
        pagesByNode["\(session)/\(node)"]
    }

    // MARK: webRequest ops

    func handle(event: [String: Any]) {
        guard let rid = (event["rid"] as? NSNumber)?.intValue,
              let op = event["op"] as? String else { return }
        switch op {
        case "page":
            openPage(rid: rid, event: event)
        case "navigate":
            navigate(rid: rid, event: event)
        case "closePage":
            close(rid: rid, notifyEngine: true)
        case "eval":
            evaluate(rid: rid, event: event)
        default:
            break
        }
    }

    private func openPage(rid: Int, event: [String: Any]) {
        let urlString = event["url"] as? String ?? ""
        let session = (event["session"] as? NSNumber)?.intValue ?? -1
        let node = (event["node"] as? NSNumber)?.intValue ?? -1

        let page = RemotePage(rid: rid, session: session, node: node)
        page.interfaces = event["interfaces"] as? [String: [String]] ?? [:]
        page.answering = event["answering"] as? [String: [String]] ?? [:]

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = configuration.userContentController
        controller.add(self, name: "cs3")
        controller.add(self, name: "cs3reply")
        // The JavaScript interfaces the extension gave its WebView, created
        // on every page load before the page's own scripts run.
        if let bootstrap = interfaceBootstrap(page: page) {
            controller.addUserScript(WKUserScript(source: bootstrap, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }

        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        if let userAgent = event["userAgent"] as? String, !userAgent.isEmpty {
            view.customUserAgent = userAgent
        }
        page.webView = view
        pagesByRid[rid] = page
        pagesByNode["\(session)/\(node)"] = page

        objectWillChange.send()
        load(page: page, urlString: urlString, headers: event["headers"] as? [String: String])
    }

    private func navigate(rid: Int, event: [String: Any]) {
        guard let page = pagesByRid[rid] else { return }
        load(page: page, urlString: event["url"] as? String ?? "", headers: event["headers"] as? [String: String])
    }

    private func load(page: RemotePage, urlString: String, headers: [String: String]?) {
        guard let url = URL(string: urlString) else { return }
        var request = URLRequest(url: url, timeoutInterval: 30)
        if let agent = headers?["User-Agent"] ?? headers?["user-agent"] {
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
        }
        if let referer = headers?["Referer"] ?? headers?["referer"] {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        page.webView?.load(request)
    }

    private func evaluate(rid: Int, event: [String: Any]) {
        // The eval's own rid carries the answer; `page` names the page.
        let pageRid = (event["page"] as? NSNumber)?.intValue ?? rid
        let script = event["script"] as? String ?? ""
        guard let page = pagesByRid[pageRid], let view = page.webView else {
            Task { try? await self.engine.webAnswer(rid: rid, answer: ["result": "null"]) }
            return
        }
        view.evaluateJavaScript(script) { [weak self] value, _ in
            let result = Self.jsonText(of: value)
            Task { try? await self?.engine.webAnswer(rid: rid, answer: ["result": result]) }
        }
    }

    /// A JS result as the engine wants it: JSON text ("null" when it can't).
    private static func jsonText(of value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "null" }
        if JSONSerialization.isValidJSONObject([value]),
           let data = try? JSONSerialization.data(withJSONObject: [value]),
           let text = String(data: data, encoding: .utf8) {
            return String(text.dropFirst().dropLast())
        }
        if let text = value as? String {
            if let data = try? JSONSerialization.data(withJSONObject: [text]),
               let quoted = String(data: data, encoding: .utf8) {
                return String(quoted.dropFirst().dropLast())
            }
        }
        return "null"
    }

    func close(rid: Int, notifyEngine: Bool) {
        guard let page = pagesByRid.removeValue(forKey: rid) else { return }
        pagesByNode.removeValue(forKey: "\(page.session)/\(page.node)")
        page.webView?.stopLoading()
        page.webView = nil
        objectWillChange.send()
        if notifyEngine {
            Task { try? await self.engine.webPage(rid: rid, type: "closed", fields: [:]) }
        }
    }

    /// The engine's own answer to a call the page posted (`call` type).
    private func resolveCall(page: RemotePage, callId: Int, answer: [String: Any]) {
        guard callId > 0, let view = page.webView else { return }
        let payload: Any = answer["value"] ?? (answer["error"] as? String) ?? NSNull()
        guard JSONSerialization.isValidJSONObject([payload]),
              let data = try? JSONSerialization.data(withJSONObject: [payload]),
              let json = String(data: data, encoding: .utf8) else { return }
        view.evaluateJavaScript("window.__cs3 && window.__cs3.resolve(\(callId), \(json))", completionHandler: nil)
    }

    /// Creates `window.<Name>.<method>(...)` for every JavaScript interface
    /// the extension gave its WebView; answering methods resolve a Promise.
    /// Runs as a user script on every navigation of the page.
    private func interfaceBootstrap(page: RemotePage) -> String? {
        let names = Set(page.interfaces.keys).union(page.answering.keys)
        guard !names.isEmpty else { return nil }
        var source = "window.__cs3={seq:1,pending:{}};"
        source += "window.__cs3.call=function(name,method,args,reply){var id=reply?window.__cs3.seq++:0;"
        source += "window.webkit.messageHandlers.cs3.postMessage(JSON.stringify({cs3js:1,name:name,method:method,args:args,id:id}));"
        source += "if(!reply)return;"
        source += "return new Promise(function(res,rej){window.__cs3.pending[id]={res:res,rej:rej};});};"
        source += "window.__cs3.resolve=function(id,value){var p=window.__cs3.pending[id];if(p){delete window.__cs3.pending[id];p.res(value);}};"
        for name in names {
            let methods = Set(page.interfaces[name] ?? []).union(page.answering[name] ?? [])
            let answering = Set(page.answering[name] ?? [])
            let object = methods.map { method in
                let reply = answering.contains(method) ? "true" : "false"
                return "\(Self.jsProperty(method)):function(){return window.__cs3.call('\(Self.jsEscape(name))','\(Self.jsEscape(method))',Array.prototype.slice.call(arguments),\(reply));}"
            }
            source += "window.\(Self.jsProperty(name))={\(object.joined(separator: ","))};"
        }
        return source
    }

    private static func jsEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private static func jsProperty(_ text: String) -> String {
        // A name like "Android" is already a valid property; anything else is
        // quoted through the interface lookup, so keep identifiers only.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_$")
        let chars = text.unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(chars))
    }

    /// Reports the WebView's cookies so the engine's CookieManager stand-in
    /// sees what the page set (an extension's own Cloudflare poll reads them).
    private func reportCookies(page: RemotePage, into fields: inout [String: Any?]) async {
        guard let store = page.webView?.configuration.websiteDataStore else { return }
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        fields["cookies"] = cookies.map { cookie in
            ["domain": cookie.domain, "name": cookie.name, "value": cookie.value]
        }
    }
}

/// One remote page: the engine's rid, where it renders, its WebView and the
/// JavaScript interfaces the extension gave it.
final class RemotePage {
    let rid: Int
    let session: Int
    let node: Int
    var webView: WKWebView?
    var interfaces: [String: [String]] = [:]
    var answering: [String: [String]] = [:]

    init(rid: Int, session: Int, node: Int) {
        self.rid = rid
        self.session = session
        self.node = node
    }
}

// MARK: WKNavigationDelegate — page events to the engine

extension ExtensionPageCoordinator: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let page = pageFor(webView) else { return }
        Task {
            var fields: [String: Any?] = ["url": webView.url?.absoluteString ?? ""]
            await self.reportCookies(page: page, into: &fields)
            try? await self.engine.webPage(rid: page.rid, type: "started", fields: fields)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let page = pageFor(webView) else { return }
        Task {
            var fields: [String: Any?] = [
                "url": webView.url?.absoluteString ?? "",
                "title": webView.title ?? "",
            ]
            await self.reportCookies(page: page, into: &fields)
            try? await self.engine.webPage(rid: page.rid, type: "finished", fields: fields)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard let page = pageFor(webView) else { return }
        let fields: [String: Any?] = [
            "url": webView.url?.absoluteString ?? "",
            "code": (error as NSError).code,
            "text": error.localizedDescription,
            "mainFrame": true,
        ]
        Task { try? await self.engine.webPage(rid: page.rid, type: "failed", fields: fields) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard let page = pageFor(webView) else { return }
        let fields: [String: Any?] = [
            "url": webView.url?.absoluteString ?? "",
            "code": (error as NSError).code,
            "text": error.localizedDescription,
            "mainFrame": true,
        ]
        Task { try? await self.engine.webPage(rid: page.rid, type: "failed", fields: fields) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, url.host != nil, let page = pageFor(webView) {
            let fields: [String: Any?] = [
                "url": url.absoluteString,
                "method": navigationAction.request.httpMethod ?? "GET",
                "headers": navigationAction.request.allHTTPHeaderFields ?? [:],
                "mainFrame": navigationAction.targetFrame?.isMainFrame ?? false,
            ]
            Task { try? await self.engine.webPage(rid: page.rid, type: "request", fields: fields) }
        }
        decisionHandler(.allow)
    }

    private func pageFor(_ webView: WKWebView) -> RemotePage? {
        pagesByRid.values.first { $0.webView === webView }
    }
}

// MARK: WKScriptMessageHandler + WKUIDelegate — interfaces and dialogs

extension ExtensionPageCoordinator: WKScriptMessageHandler, WKUIDelegate {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let page = pageForMessage(message) else { return }
        // The page posted the JSON the engine expects as the call's message.
        guard let raw = message.body as? String else { return }
        // A call with an id expects its answer back in the page; the rest are
        // one-way interface calls.
        let callId = Self.callId(of: raw) ?? 0
        let type = callId > 0 ? "call" : "message"
        Task {
            do {
                let answer = try await self.engine.webPage(rid: page.rid, type: type, fields: ["message": raw])
                if callId > 0 {
                    self.resolveCall(page: page, callId: callId, answer: answer)
                }
            } catch {
                if callId > 0 {
                    self.resolveCall(page: page, callId: callId, answer: [:])
                }
            }
        }
    }

    private static func callId(of raw: String) -> Int? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (json["id"] as? NSNumber)?.intValue
    }

    private func pageForMessage(_ message: WKScriptMessage) -> RemotePage? {
        guard let webView = message.webView else { return nil }
        return pagesByRid.values.first { $0.webView === webView }
    }

    // The page's own alert / confirm / prompt: the extension's chrome client
    // hears them through the engine first; `show` leaves the dialog to us.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        askDialog(webView: webView, kind: "alert", message: message, defaultText: nil) { _, _ in
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        askDialog(webView: webView, kind: "confirm", message: message, defaultText: nil) { accept, _ in
            completionHandler(accept)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        askDialog(webView: webView, kind: "prompt", message: prompt, defaultText: defaultText) { accept, text in
            completionHandler(accept ? (text ?? "") : nil)
        }
    }

    private func askDialog(webView: WKWebView, kind: String, message: String,
                           defaultText: String?, completion: @escaping (Bool, String?) -> Void) {
        guard let page = pageFor(webView) else {
            completion(false, nil)
            return
        }
        Task {
            let answer = try? await self.engine.webPage(rid: page.rid, type: "dialog", fields: [
                "kind": kind, "message": message, "url": webView.url?.absoluteString ?? "",
                "defaultText": defaultText,
            ])
            // `{accept}` is the extension's own answer; `{show: true}` leaves
            // the dialog to the app.
            if let show = (answer?["show"] as? Bool), show {
                await MainActor.run {
                    self.presentAppDialog(webView: webView, kind: kind, message: message,
                                          defaultText: defaultText, completion: completion)
                }
            } else if let accept = (answer?["accept"] as? Bool) {
                completion(accept, (answer?["text"] as? String))
            } else {
                // The engine had no answer: cancel, as Android does.
                completion(false, nil)
            }
        }
    }

    private func presentAppDialog(webView: WKWebView, kind: String, message: String,
                                  defaultText: String?, completion: @escaping (Bool, String?) -> Void) {
        guard let controller = viewControllerFor(webView) else {
            completion(false, nil)
            return
        }
        let alert = UIAlertController(
            title: webView.url?.host ?? "Extension",
            message: message,
            preferredStyle: .alert
        )
        if kind == "prompt" {
            alert.addTextField { field in field.text = defaultText }
        }
        if kind != "alert" {
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
                completion(false, nil)
            })
        }
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completion(true, alert.textFields?.first?.text)
        })
        controller.present(alert, animated: true)
    }

    private func viewControllerFor(_ webView: WKWebView) -> UIViewController? {
        var responder: UIResponder? = webView
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        // Fall back to the key window's root.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap { $0.keyWindow?.rootViewController }.first
    }
}
