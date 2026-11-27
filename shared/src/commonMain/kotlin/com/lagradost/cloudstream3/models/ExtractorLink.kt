package com.lagradost.cloudstream3.utils

import kotlinx.serialization.Serializable

/**
 * Video link models ported from the CloudStream Android app ExtractorApi.kt.
 */
interface IDownloadableMinimum {
    val url: String
    val referer: String
    val headers: Map<String, String>
}

enum class ExtractorLinkType {
    VIDEO,
    M3U8,
    DASH,
    TORRENT,
    MAGNET;

    fun getMimeType(): String = when (this) {
        VIDEO -> "video/mp4"
        M3U8 -> "application/x-mpegurl"
        DASH -> "application/dash+xml"
        TORRENT -> "application/x-bittorrent"
        MAGNET -> "text/plain"
    }
}

@Serializable
open class ExtractorLink(
    open val source: String,
    open val name: String,
    override val url: String,
    override var referer: String,
    open var quality: Int,
    override var headers: Map<String, String> = mapOf(),
    open var extractorData: String? = null,
    open var type: ExtractorLinkType,
    open var audioTracks: List<AudioFile> = emptyList(),
) : IDownloadableMinimum {
    val isM3u8: Boolean get() = type == ExtractorLinkType.M3U8
    val isDash: Boolean get() = type == ExtractorLinkType.DASH

    /** All headers including referer, ready for playback requests. */
    fun getAllHeaders(): Map<String, String> {
        return if (referer.isBlank()) {
            headers
        } else {
            headers + mapOf("Referer" to referer)
        }
    }
}

@Serializable
data class AudioFile(
    var url: String,
    var headers: Map<String, String>? = null,
)

class DrmExtractorLink(
    override val source: String,
    override val name: String,
    override val url: String,
    override var referer: String,
    override var quality: Int,
    override var headers: Map<String, String> = mapOf(),
    override var extractorData: String? = null,
    override var type: ExtractorLinkType = ExtractorLinkType.DASH,
    var kid: String? = null,
    var key: String? = null,
    var uuid: String = "",
    var kty: String? = null,
    var keyRequestParameters: HashMap<String, String> = hashMapOf(),
    var licenseUrl: String? = null,
) : ExtractorLink(
    source = source,
    name = name,
    url = url,
    referer = referer,
    quality = quality,
    headers = headers,
    extractorData = extractorData,
    type = type,
)

enum class Qualities(var value: Int, val defaultPriority: Int) {
    Unknown(400, 4),
    P144(144, 0),
    P240(240, 2),
    P360(360, 3),
    P480(480, 4),
    P720(720, 5),
    P1080(1080, 6),
    P1440(1440, 7),
    P2160(2160, 8);

    companion object {
        fun getStringByInt(ext: Int?): String? {
            val qual = entries.filter { it.value != 400 }.firstOrNull { it.value == ext }
            return if (ext == 400 || ext == null) "Auto" else qual?.let { "${it.value}p" }
        }

        fun getQualityFromName(value: String?): Qualities? {
            if (value == null) return null
            return when (value.replace("p", "").trim()) {
                "144" -> P144
                "240" -> P240
                "360" -> P360
                "480" -> P480
                "720" -> P720
                "1080" -> P1080
                "1440", "2k" -> P1440
                "2160", "4k" -> P2160
                else -> null
            }
        }
    }
}

/** Sorts links by quality (highest first). */
fun sortUrls(urls: List<ExtractorLink>): List<ExtractorLink> {
    return urls.sortedByDescending { it.quality }
}

/**
 * A subtitle file offered by a provider. The [url] may also be a
 * `data:text/vtt;base64,...` URI for embedded subtitles.
 */
@Serializable
data class SubtitleFile(
    var lang: String,
    var url: String,
    var headers: Map<String, String>? = null,
) {
    val langTag: String? get() = null
}

/**
 * Base class for built-in extractors (compiled into the app).
 * Mirrors the Android ExtractorApi so extension extractor code can be
 * compiled in without changes.
 */
abstract class ExtractorApi {
    abstract val name: String
    abstract val mainUrl: String
    abstract val requiresReferer: Boolean

    suspend fun getUrl(
        url: String,
        referer: String? = null,
        subtitleCallback: (SubtitleFile) -> Unit = {},
        callback: (ExtractorLink) -> Unit,
    ): Boolean {
        return try {
            extractor(url, referer ?: mainUrl, subtitleCallback, callback) ?: false
        } catch (t: Throwable) {
            logError(t)
            false
        }
    }

    open suspend fun extractor(
        url: String,
        referer: String,
        subtitleCallback: (SubtitleFile) -> Unit,
        callback: (ExtractorLink) -> Unit,
    ): Boolean? = null

    companion object {
        private val apis = mutableListOf<ExtractorApi>()

        fun addExtractor(api: ExtractorApi) {
            if (apis.none { it.name == api.name }) apis.add(api)
        }

        fun allExtractors(): List<ExtractorApi> = apis.toList()

        /**
         * Finds a matching built-in extractor for [url] and resolves it.
         */
        suspend fun loadExtractor(
            url: String,
            referer: String? = null,
            subtitleCallback: (SubtitleFile) -> Unit = {},
            callback: (ExtractorLink) -> Unit,
        ): Boolean {
            val normalUrl = url.trim()
            val api = allExtractors().firstOrNull { normalUrl.startsWith(it.mainUrl) }
            return api?.getUrl(normalUrl, referer, subtitleCallback, callback) ?: false
        }
    }
}

/**
 * Builder for ExtractorLink — mirrors the Android extension API so provider
 * code written for CloudStream compiles unchanged.
 */
suspend fun newExtractorLink(
    source: String,
    name: String,
    url: String,
    type: ExtractorLinkType? = null,
    initializer: suspend ExtractorLink.() -> Unit,
): ExtractorLink {
    val inferredType = type ?: when {
        url.contains(".m3u8") -> ExtractorLinkType.M3U8
        url.contains(".mpd") -> ExtractorLinkType.DASH
        else -> ExtractorLinkType.VIDEO
    }
    return ExtractorLink(
        source = source,
        name = name,
        url = url,
        referer = "",
        quality = Qualities.Unknown.value,
        type = inferredType,
    ).apply { initializer() }
}
