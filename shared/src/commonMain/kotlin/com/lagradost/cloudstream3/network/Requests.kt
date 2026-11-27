package com.lagradost.cloudstream3.network

import com.fleeksoft.ksoup.Ksoup
import com.fleeksoft.ksoup.nodes.Document
import com.lagradost.cloudstream3.utils.CookieStore
import com.lagradost.cloudstream3.utils.defaultJson
import com.lagradost.cloudstream3.utils.getSystemCookies
import com.lagradost.cloudstream3.utils.logError
import com.lagradost.cloudstream3.utils.logInfo
import io.ktor.client.HttpClient
import io.ktor.client.engine.darwin.Darwin
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.UserAgent
import io.ktor.client.plugins.timeout
import io.ktor.client.request.delete
import io.ktor.client.request.get
import io.ktor.client.request.head
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.put
import io.ktor.client.request.setBody
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsBytes
import io.ktor.client.statement.bodyAsText
import io.ktor.client.statement.request
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpMethod
import io.ktor.http.Parameters
import io.ktor.http.contentType
import io.ktor.http.formUrlEncode
import io.ktor.http.takeFrom

/** Default desktop Chrome user agent, same as the Android app. */
const val USER_AGENT =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36"

/**
 * HTTP client singleton factory.
 *
 * The Darwin engine wraps NSURLSession:
 *  - it transparently uses cookies from NSHTTPCookieStorage (which WKWebView
 *    syncs into), so Cloudflare clearance cookies captured by the WebView
 *    are automatically sent with subsequent requests;
 *  - it supports http:// endpoints (ATS exception configured in Info.plist),
 *    which is required for many streaming sources.
 */
object HttpClientFactory {
    val client: HttpClient by lazy {
        HttpClient(Darwin) {
            followRedirects = true
            expectSuccess = false
            install(UserAgent) {
                agent = USER_AGENT
            }
            install(HttpTimeout)
        }
    }
}

/**
 * Response wrapper mirroring NiceHttp's Response from the Android app:
 * exposes .text, .code, .headers, .ok, .url, .parsed<T>() and .document.
 */
class NiceResponse(
    val requestUrl: String,
    val code: Int,
    val headers: Map<String, String>,
    val text: String,
    val bytes: ByteArray?,
    /** Final URL after redirects. */
    val url: String,
    val cookies: Map<String, String>,
) {
    val ok: Boolean get() = code in 200..299

    val document: Document by lazy {
        Ksoup.parse(text)
    }

    inline fun <reified T : Any> parsed(): T {
        return defaultJson.decodeFromString<T>(text)
    }

    inline fun <reified T : Any> parsedSafe(): T? {
        return try {
            parsed<T>()
        } catch (t: Throwable) {
            logError(t)
            null
        }
    }

    fun safeGetHeader(name: String): String? {
        return headers.entries.firstOrNull { it.key.equals(name, ignoreCase = true) }?.value
    }

    override fun toString(): String {
        return "NiceResponse(code=$code, url=$url)"
    }
}

/**
 * The HTTP layer used by every provider — a Kotlin Multiplatform port of
 * NiceHttp's `Requests` (OkHttp) from the Android app, built on Ktor.
 *
 * Cloudflare / DDoS-Guard challenges are detected automatically and solved
 * with a headless WKWebView (WebViewResolver), then the request is retried
 * with the cleared cookies — identical behaviour to the Android app.
 */
class Requests {
    var defaultHeaders: MutableMap<String, String> = mutableMapOf()
    var defaultCookies: MutableMap<String, String> = mutableMapOf()
    var maxRedirections: Int = 10

    suspend fun get(
        url: String,
        headers: Map<String, String> = mapOf(),
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
        cacheTime: Long = -1,
        allowRedirects: Boolean = true,
    ): NiceResponse = request(
        method = HttpMethod.Get, url = url, headers = headers, cookies = cookies,
        referer = referer, timeoutMs = timeoutMs, userAgent = userAgent,
        data = null, json = null, bytes = null, allowRedirects = allowRedirects,
    )

    suspend fun post(
        url: String,
        headers: Map<String, String> = mapOf(),
        data: Map<String, String>? = null,
        json: String? = null,
        bytes: ByteArray? = null,
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
        cacheTime: Long = -1,
        allowRedirects: Boolean = true,
    ): NiceResponse = request(
        method = HttpMethod.Post, url = url, headers = headers, cookies = cookies,
        referer = referer, timeoutMs = timeoutMs, userAgent = userAgent,
        data = data, json = json, bytes = bytes, allowRedirects = allowRedirects,
    )

    suspend fun put(
        url: String,
        headers: Map<String, String> = mapOf(),
        data: Map<String, String>? = null,
        json: String? = null,
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
    ): NiceResponse = request(
        method = HttpMethod.Put, url = url, headers = headers, cookies = cookies,
        referer = referer, timeoutMs = timeoutMs, userAgent = userAgent,
        data = data, json = json, bytes = null, allowRedirects = true,
    )

    suspend fun delete(
        url: String,
        headers: Map<String, String> = mapOf(),
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
    ): NiceResponse = request(
        method = HttpMethod.Delete, url = url, headers = headers, cookies = cookies,
        referer = referer, timeoutMs = timeoutMs, userAgent = userAgent,
        data = null, json = null, bytes = null, allowRedirects = true,
    )

    suspend fun head(
        url: String,
        headers: Map<String, String> = mapOf(),
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
    ): NiceResponse = request(
        method = HttpMethod.Head, url = url, headers = headers, cookies = cookies,
        referer = referer, timeoutMs = timeoutMs, userAgent = userAgent,
        data = null, json = null, bytes = null, allowRedirects = true,
    )

    suspend fun request(
        method: HttpMethod,
        url: String,
        headers: Map<String, String> = mapOf(),
        cookies: Map<String, String> = mapOf(),
        referer: String? = null,
        timeoutMs: Long? = null,
        userAgent: String? = null,
        data: Map<String, String>? = null,
        json: String? = null,
        bytes: ByteArray? = null,
        allowRedirects: Boolean = true,
    ): NiceResponse {
        var response = doHttp(method, url, headers, cookies, referer, timeoutMs, userAgent, data, json, bytes, allowRedirects)

        // Automatic Cloudflare / DDoS-Guard handling (port of CloudflareKiller).
        val challengeKind = detectChallenge(response)
        if (challengeKind != null) {
            logInfo("Challenge detected ($challengeKind) for $url — solving with WKWebView")
            val solved = bypassChallenge(challengeKind, url)
            response = doHttp(
                method, url,
                headers = headers + (CookieStore.getUserAgent(url)?.let { mapOf("user-agent" to it) } ?: emptyMap()),
                cookies = cookies + CookieStore.getCookies(url) + getSystemCookies(url),
                referer = referer, timeoutMs = timeoutMs, userAgent = CookieStore.getUserAgent(url) ?: userAgent,
                data = data, json = json, bytes = bytes, allowRedirects = allowRedirects,
            )
            if (detectChallenge(response) != null && solved) {
                logInfo("Challenge still active after bypass for $url")
            }
        }

        return response
    }

    private enum class Challenge { Cloudflare, DdosGuard }

    private fun detectChallenge(res: NiceResponse): Challenge? {
        val server = res.safeGetHeader("server")?.lowercase() ?: ""
        if (server.contains("cloudflare") && (res.code == 403 || res.code == 503)) {
            val marker = res.text.contains("Just a moment", ignoreCase = true) ||
                res.text.contains("cf_chl", ignoreCase = true) ||
                res.text.contains("challenge-platform", ignoreCase = true)
            if (marker || res.text.length < 2000) return Challenge.Cloudflare
        }
        if (server.contains("ddos-guard") && res.code == 403) return Challenge.DdosGuard
        if (res.safeGetHeader("ddg") != null && res.code == 403) return Challenge.DdosGuard
        return null
    }

    private suspend fun bypassChallenge(kind: Challenge, url: String): Boolean {
        return try {
            when (kind) {
                Challenge.Cloudflare -> {
                    // Drive a headless WKWebView through the challenge.
                    val resolver = WebViewResolver(
                        interceptUrl = Regex(".^"),
                        additionalUrls = listOf(Regex(".")),
                        userAgent = null,
                        timeout = 60_000L,
                    )
                    resolver.resolveAndSave(url)
                    true
                }
                Challenge.DdosGuard -> {
                    val check = try {
                        HttpClientFactory.client.get("https://check.ddos-guard.net/check.js")
                    } catch (t: Throwable) {
                        logError(t)
                        null
                    }
                    // The check response carries the clearance cookies.
                    val setCookies = check?.headers?.getAll(HttpHeaders.SetCookie) ?: emptyList()
                    CookieStore.setCookiesFromResponse(url, setCookies)
                    true
                }
            }
        } catch (t: Throwable) {
            logError(t)
            false
        }
    }

    private suspend fun doHttp(
        method: HttpMethod,
        url: String,
        headers: Map<String, String>,
        cookies: Map<String, String>,
        referer: String?,
        timeoutMs: Long?,
        userAgent: String?,
        data: Map<String, String>?,
        json: String?,
        bytes: ByteArray?,
        allowRedirects: Boolean,
    ): NiceResponse {
        val client = HttpClientFactory.client
        val mergedHeaders = defaultHeaders + headers
        val mergedCookies = defaultCookies + cookies + CookieStore.getCookies(url) + getSystemCookies(url)

        val response: HttpResponse = try {
            when (method) {
                HttpMethod.Get -> client.get(url) { applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects) }
                HttpMethod.Head -> client.head(url) { applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects) }
                HttpMethod.Delete -> client.delete(url) { applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects) }
                HttpMethod.Post -> client.post(url) {
                    applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects)
                    when {
                        bytes != null -> {
                            setBody(bytes)
                            contentType(ContentType.Application.OctetStream)
                        }
                        json != null -> {
                            setBody(json)
                            contentType(ContentType.Application.Json)
                        }
                        data != null && data.isNotEmpty() -> {
                            setBody(data.toList().formUrlEncode())
                            contentType(ContentType.Application.FormUrlEncoded)
                        }
                    }
                }
                HttpMethod.Put -> client.put(url) {
                    applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects)
                    when {
                        json != null -> {
                            setBody(json)
                            contentType(ContentType.Application.Json)
                        }
                        data != null && data.isNotEmpty() -> {
                            setBody(data.toList().formUrlEncode())
                            contentType(ContentType.Application.FormUrlEncoded)
                        }
                    }
                }
                else -> client.get(url) { applyRequest(mergedHeaders, mergedCookies, referer, userAgent, timeoutMs, allowRedirects) }
            }
        } catch (t: Throwable) {
            logError(t)
            return NiceResponse(
                requestUrl = url,
                code = -1,
                headers = emptyMap(),
                text = "",
                bytes = null,
                url = url,
                cookies = emptyMap(),
            )
        }

        // Persist received cookies for the host.
        val setCookies = response.headers.getAll(HttpHeaders.SetCookie) ?: emptyList()
        if (setCookies.isNotEmpty()) {
            CookieStore.setCookiesFromResponse(url, setCookies)
        }

        val responseBytes = if (method == HttpMethod.Head) null else response.bodyAsBytes()
        val responseHeaders = response.headers.entries().associate { (k, v) -> k to v.joinToString(", ") }

        return NiceResponse(
            requestUrl = url,
            code = response.status.value,
            headers = responseHeaders,
            text = responseBytes?.decodeToString() ?: "",
            bytes = responseBytes,
            url = response.request.url.toString(),
            cookies = mergedCookies,
        )
    }

    private fun io.ktor.client.request.HttpRequestBuilder.applyRequest(
        headers: Map<String, String>,
        cookies: Map<String, String>,
        referer: String?,
        userAgent: String?,
        timeoutMs: Long?,
        allowRedirects: Boolean,
    ) {
        headers.forEach { (k, v) -> header(k, v) }
        if (cookies.isNotEmpty()) {
            header(HttpHeaders.Cookie, cookies.entries.joinToString("; ") { "${it.key}=${it.value}" })
        }
        referer?.let { header(HttpHeaders.Referrer, it) }
        userAgent?.let { header(HttpHeaders.UserAgent, it) }
        timeoutMs?.let {
            timeout {
                requestTimeoutMillis = it
            }
        }
    }
}

/** Global request instances, mirroring the Android app. */
var app = Requests().apply {
    defaultHeaders = mutableMapOf("user-agent" to USER_AGENT)
}

var insecureApp = Requests().apply {
    defaultHeaders = mutableMapOf("user-agent" to USER_AGENT)
}

/**
 * Merges headers + cookies into one map (port of RequestsHelper.getHeaders).
 */
fun getHeaders(headers: Map<String, String>, cookie: Map<String, String>): Map<String, String> {
    val cookieMap = if (cookie.isNotEmpty()) {
        mapOf(HttpHeaders.Cookie to cookie.entries.joinToString("; ") { "${it.key}=${it.value}" })
    } else {
        emptyMap()
    }
    return mapOf(HttpHeaders.UserAgent to USER_AGENT) + headers + cookieMap
}

/** Builds a Parameters object for form posts (used by sync providers). */
fun paramsOf(vararg pairs: Pair<String, String>): Parameters =
    Parameters.build {
        pairs.forEach { (k, v) -> append(k, v) }
    }
