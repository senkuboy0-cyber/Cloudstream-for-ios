package com.lagradost.cloudstream3.utils

import kotlinx.serialization.json.Json

/**
 * JSON helpers matching NiceHttp/Jackson behaviour from the Android app.
 */
val defaultJson: Json = Json {
    ignoreUnknownKeys = true
    isLenient = true
    coerceInputValues = true
    encodeDefaults = true
    explicitNulls = false
}

inline fun <reified T : Any> parseJson(text: String?): T? {
    if (text.isNullOrBlank()) return null
    return try {
        defaultJson.decodeFromString<T>(text)
    } catch (t: Throwable) {
        logError(t)
        null
    }
}

inline fun <reified T : Any> parseJson(text: String?, defaultValue: T): T {
    return parseJson<T>(text) ?: defaultValue
}

inline fun <reified T> toJson(value: T?): String? {
    if (value == null) return null
    return try {
        defaultJson.encodeToString(value)
    } catch (t: Throwable) {
        logError(t)
        null
    }
}
