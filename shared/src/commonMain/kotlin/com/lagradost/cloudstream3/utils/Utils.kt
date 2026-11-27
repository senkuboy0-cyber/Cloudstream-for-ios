package com.lagradost.cloudstream3.utils

/**
 * Platform time / clock utilities.
 */
expect fun systemTimeMillis(): Long

object TimeUtils {
    fun currentTimeMillis(): Long = systemTimeMillis()
}

fun logError(t: Throwable) {
    println("CloudStreamError: ${t::class.simpleName}: ${t.message}")
    t.stackTraceToString().take(2000).let { println(it) }
}

fun logInfo(text: String) {
    println("CloudStreamInfo: $text")
}

/** Base64 helpers (kotlin.io.encoding works on all KMP targets). */
fun base64Encode(string: String): String =
    kotlin.io.encoding.Base64.Default.encode(string.encodeToByteArray())

fun base64Decode(string: String): String =
    kotlin.io.encoding.Base64.Default.decode(string).decodeToString()

fun base64DecodeBytes(string: String): ByteArray =
    kotlin.io.encoding.Base64.Default.decode(string)

fun base64EncodeBytes(bytes: ByteArray): String =
    kotlin.io.encoding.Base64.Default.encode(bytes)

/** Safe string helpers ported from the Android app. */
fun String?.safeSubstring(begin: Int, end: Int): String? {
    return if (this == null || begin < 0 || end > this.length || begin > end) {
        null
    } else {
        this.substring(begin, end)
    }
}

fun fixTitle(string: String?): String? {
    if (string == null) return null
    return string.trim()
        .replace(Regex("""(\\\d+\\n|\\\n|\\"|\\')"""), " ")
        .replace(Regex("""(\\\d+\\n|\\\n|\\"|\\')"""), " ")
        .replace(Regex("""(\\n|\\')"""), " ")
        .replace(Regex("""(\n|\\')"""), " ")
}

fun String.toRegexSafe(): Regex? = try {
    Regex(this)
} catch (t: Throwable) {
    logError(t)
    null
}
