package com.lagradost.cloudstream3.network

import com.lagradost.cloudstream3.utils.CookieStore
import com.lagradost.cloudstream3.utils.getSystemCookies

/**
 * A network request captured by the WebView resolver.
 */
data class WebRequest(
    val url: String,
    val method: String,
    val headers: Map<String, String>,
    val body: String? = null,
)

/**
 * Result of a WebView resolution pass.
 * All fields are primitive-safe for Swift interop (WKWebView bridge).
 */
class WebViewResolution(
    /** URL of the request matching [WebViewResolver.interceptUrl] (e.g. the stream url). */
    val interceptedUrl: String?,
    /** URLs of requests matching the additional patterns. */
    val matchedUrls: List<String>,
    /** Merged cookies captured by the WebView as JSON object {"name":"value"}. */
    val cookiesJson: String,
    /** User agent the WebView used (needed to replay challenge requests). */
    val userAgent: String?,
)

/**
 * Interface implemented by the Swift side (WKWebView).
 * The iOS app registers an implementation at startup via
 * `setWebViewResolverHandler` (see Api.kt).
 * Complex structures are passed as JSON strings for clean interop.
 */
interface WebViewResolverHandler {
    suspend fun resolve(
        url: String,
        interceptPattern: String,
        additionalPatternsJson: String,
        userAgent: String?,
        script: String?,
        headersJson: String,
        method: String,
        referer: String?,
        timeoutMs: Long,
    ): WebViewResolution?
}

/** Bridge object the Swift app sets at launch. */
object WebViewBridge {

    var handler: WebViewResolverHandler? = null
}

/** Without fixing this the WebView will not save cookies. */
const val WEBVIEW_DEFAULT_TIMEOUT = 60_000L

/**
 * Port of the Android WebViewResolver. On Android this drives a headless
 * android.webkit.WebView; on iOS it drives a headless WKWebView through the
 * [WebViewBridge] (Cloudflare challenges, captchas and JS redirects).
 */
expect class WebViewResolver(
    interceptUrl: Regex,
    additionalUrls: List<Regex> = emptyList(),
    userAgent: String? = null,
    useOkhttp: Boolean = false,
    script: String? = null,
    scriptCallback: ((String) -> Unit)? = null,
    timeout: Long = WEBVIEW_DEFAULT_TIMEOUT,
) {
    suspend fun resolveUsingWebView(
        url: String,
        referer: String? = null,
        headers: Map<String, String> = emptyMap(),
        method: String = "GET",
        requestCallBack: (WebRequest) -> Boolean = { true },
    ): Pair<WebRequest?, List<WebRequest>>

    companion object {
        /** User agent of the platform WebView (set by the iOS app on launch). */
        var webViewUserAgent: String?

        val DEFAULT_TIMEOUT: Long
    }
}

/**
 * Convenience: resolves [url] and stores all resulting cookies, mirroring
 * how CloudflareKiller uses the resolver on Android.
 */
suspend fun WebViewResolver.resolveAndSave(url: String): Pair<WebRequest?, List<WebRequest>> {
    val result = resolveUsingWebView(url)
    val hostUrl = result.first?.url ?: url
    result.second.forEach { request ->
        // Cookies harvested by WKWebView are already in the OS store;
        // mirror them into the per-host persistent store as well.
        val cookies = getSystemCookies(request.url)
        if (cookies.isNotEmpty()) {
            CookieStore.setCookies(hostUrl, cookies)
        }
    }
    result.first?.let { intercepted ->
        val cookies = getSystemCookies(intercepted.url)
        if (cookies.isNotEmpty()) {
            CookieStore.setCookies(hostUrl, cookies)
        }
    }
    return result
}
