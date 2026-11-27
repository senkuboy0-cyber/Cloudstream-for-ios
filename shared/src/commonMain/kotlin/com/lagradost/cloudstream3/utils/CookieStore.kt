package com.lagradost.cloudstream3.utils

import kotlinx.serialization.Serializable

/**
 * Per-host cookie storage used for Cloudflare / DDoS-Guard bypasses and
 * general session handling.
 *
 * On iOS, cookies are additionally synced with NSHTTPCookieStorage so the
 * Ktor Darwin engine (NSURLSession) transparently sends cookies collected
 * by WKWebView challenge solving (mirrors the Android CookieManager flow).
 */
@Serializable
data class StoredCookie(
    val name: String,
    val value: String,
    val domain: String,
)

object CookieStore {
    private const val COOKIE_PREFIX = "cs_cookies_"
    private const val UA_PREFIX = "cs_webview_ua_"

    private fun hostOf(url: String): String {
        return try {
            val stripped = url
                .removePrefix("https://")
                .removePrefix("http://")
                .substringBefore('/')
            stripped.substringBefore(':')
        } catch (t: Throwable) {
            logError(t)
            url
        }
    }

    private fun cookieKey(url: String) = COOKIE_PREFIX + hostOf(url)

    /** Returns the cookies saved for the host of [url] (empty map if none). */
    fun getCookies(url: String): Map<String, String> {
        val stored = parseJson<List<StoredCookie>>(DataStore.store.getString(cookieKey(url)))
        return stored?.associate { it.name to it.value } ?: emptyMap()
    }

    /** Merges [cookies] into the saved cookie set for the host of [url]. */
    fun setCookies(url: String, cookies: Map<String, String>) {
        if (cookies.isEmpty()) return
        val host = hostOf(url)
        val existing = parseJson<List<StoredCookie>>(DataStore.store.getString(cookieKey(url)))
            ?.associate { it.name to it.value }
            ?.toMutableMap()
            ?: mutableMapOf()
        existing.putAll(cookies)
        val toSave = existing.map { (name, value) -> StoredCookie(name, value, host) }
        DataStore.store.putString(cookieKey(url), toJson(toSave))
        // Hand cookies to the OS so NSURLSession-based requests also see them.
        syncCookiesToSystem(host, cookies)
    }

    /** Saves all `set-cookie` style cookies for a response URL. */
    fun setCookiesFromResponse(url: String, setCookieValues: List<String>) {
        val parsed = mutableMapOf<String, String>()
        for (raw in setCookieValues) {
            val first = raw.split(';').firstOrNull() ?: continue
            val name = first.substringBefore('=').trim()
            val value = first.substringAfter('=', "").trim()
            if (name.isNotEmpty() && value.isNotEmpty()) {
                parsed[name] = value
            }
        }
        setCookies(url, parsed)
    }

    fun clearCookies(url: String) {
        DataStore.store.remove(cookieKey(url))
        clearSystemCookies(hostOf(url))
    }

    /** User agent that solved the last challenge for this host (WebView UA). */
    fun getUserAgent(url: String): String? {
        return DataStore.store.getString(UA_PREFIX + hostOf(url))
    }

    fun setUserAgent(url: String, userAgent: String?) {
        val key = UA_PREFIX + hostOf(url)
        if (userAgent == null) {
            DataStore.store.remove(key)
        } else {
            DataStore.store.putString(key, userAgent)
        }
    }
}

// ---------------------------------------------------------------------------
// Platform cookie sync hooks (implemented on iOS with NSHTTPCookieStorage).
// ---------------------------------------------------------------------------

/** Persists [cookies] into the OS cookie store for [host]. */
expect fun syncCookiesToSystem(host: String, cookies: Map<String, String>)

/** Removes all OS cookies held for [host]. */
expect fun clearSystemCookies(host: String)

/** Cookies the OS currently holds for [url] (e.g. captured by WKWebView). */
expect fun getSystemCookies(url: String): Map<String, String>
