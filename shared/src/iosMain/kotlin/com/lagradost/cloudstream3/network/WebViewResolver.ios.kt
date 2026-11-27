package com.lagradost.cloudstream3.network

import com.lagradost.cloudstream3.utils.CookieStore
import com.lagradost.cloudstream3.utils.getSystemCookies
import com.lagradost.cloudstream3.utils.logError
import com.lagradost.cloudstream3.utils.parseJson
import com.lagradost.cloudstream3.utils.toJson

/**
 * iOS implementation of WebViewResolver — delegates to the WKWebView
 * implementation registered by the Swift app at launch
 * (see CloudflareWebViewManager.swift).
 */
actual class WebViewResolver actual constructor(
    val interceptUrl: Regex,
    val additionalUrls: List<Regex>,
    val userAgent: String?,
    val useOkhttp: Boolean,
    val script: String?,
    val scriptCallback: ((String) -> Unit)?,
    val timeout: Long,
) {
    actual companion object {
        actual var webViewUserAgent: String? = null

        actual val DEFAULT_TIMEOUT: Long
            get() = WEBVIEW_DEFAULT_TIMEOUT
    }

    actual suspend fun resolveUsingWebView(
        url: String,
        referer: String?,
        headers: Map<String, String>,
        method: String,
        requestCallBack: (WebRequest) -> Boolean,
    ): Pair<WebRequest?, List<WebRequest>> {
        val handler = WebViewBridge.handler
            ?: return null to emptyList()

        val resolution = try {
            handler.resolve(
                url = url,
                interceptPattern = interceptUrl.pattern,
                additionalPatternsJson = toJson(additionalUrls.map { it.pattern }) ?: "[]",
                userAgent = userAgent ?: webViewUserAgent,
                script = script,
                headersJson = toJson(headers) ?: "{}",
                method = method,
                referer = referer,
                timeoutMs = timeout,
            ) ?: return null to emptyList()
        } catch (t: Throwable) {
            logError(t)
            return null to emptyList()
        }

        // Persist the cookies the WebView captured.
        val mergedCookies = parseJson<Map<String, String>>(resolution.cookiesJson) ?: emptyMap()
        if (mergedCookies.isNotEmpty()) {
            CookieStore.setCookies(url, mergedCookies)
        }
        resolution.userAgent?.let { solvedUa ->
            CookieStore.setUserAgent(url, solvedUa)
        }

        val intercepted = resolution.interceptedUrl?.let {
            WebRequest(url = it, method = method, headers = headers)
        }
        val matched = resolution.matchedUrls.map {
            WebRequest(url = it, method = method, headers = headers)
        }
        return intercepted to matched
    }
}
