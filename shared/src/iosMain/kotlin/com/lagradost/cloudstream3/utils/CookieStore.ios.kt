package com.lagradost.cloudstream3.utils

import platform.Foundation.NSHTTPCookie
import platform.Foundation.NSHTTPCookieDomain
import platform.Foundation.NSHTTPCookieName
import platform.Foundation.NSHTTPCookiePath
import platform.Foundation.NSHTTPCookieStorage
import platform.Foundation.NSHTTPCookieValue
import platform.Foundation.NSURL

/**
 * iOS cookie sync — NSHTTPCookieStorage is the shared cookie jar used by
 * both NSURLSession (Ktor Darwin engine) and WKWebView
 * (WKWebsiteDataStore.default().httpCookieStore syncs into it).
 */
actual fun syncCookiesToSystem(host: String, cookies: Map<String, String>) {
    try {
        val storage = NSHTTPCookieStorage.sharedHTTPCookieStorage
        cookies.forEach { (name, value) ->
            val cookie = NSHTTPCookie(
                properties = mapOf<Any?, Any?>(
                    NSHTTPCookieName to name,
                    NSHTTPCookieValue to value,
                    NSHTTPCookieDomain to host,
                    NSHTTPCookiePath to "/",
                ),
            )
            storage.setCookie(cookie)
        }
    } catch (t: Throwable) {
        logError(t)
    }
}

actual fun clearSystemCookies(host: String) {
    try {
        val storage = NSHTTPCookieStorage.sharedHTTPCookieStorage
        val cookies = storage.cookies ?: return
        cookies.filterIsInstance<NSHTTPCookie>()
            .filter { it.domain == host || it.domain == ".$host" }
            .forEach { storage.deleteCookie(it) }
    } catch (t: Throwable) {
        logError(t)
    }
}

actual fun getSystemCookies(url: String): Map<String, String> {
    return try {
        val storage = NSHTTPCookieStorage.sharedHTTPCookieStorage
        val nsUrl = NSURL(string = url) ?: return emptyMap()
        val cookies = storage.cookiesForURL(nsUrl) ?: return emptyMap()
        cookies.filterIsInstance<NSHTTPCookie>()
            .associate { it.name to (it.value ?: "") }
    } catch (t: Throwable) {
        logError(t)
        emptyMap()
    }
}
