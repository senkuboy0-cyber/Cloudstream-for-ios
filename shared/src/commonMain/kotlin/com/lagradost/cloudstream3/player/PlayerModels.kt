package com.lagradost.cloudstream3.player

import kotlinx.serialization.Serializable

/**
 * Player models ported from the Android app ui/player (IPlayer.kt and
 * PlayerSubtitleHelper.kt). The iOS AVPlayer engine implements the same
 * event model, so the UI behaviour matches the Android app.
 */
enum class CSPlayerEvent {
    Pause,
    Play,
    SeekForward,
    SeekBack,
    SkipCurrentChapter,
    NextEpisode,
    PrevEpisode,
    PlayPauseToggle,
    ToggleMute,
    Restart,
    PlayAsAudio,
}

enum class CSPlayerLoading {
    IsLoading,
    IsDone,
}

enum class PlayerEventSource {
    Player,
    UI,
    Sync,
}

/** Player events — the subset used by the player UI. */
sealed interface PlayerEvent {
    data class ErrorEvent(val exceptionMessage: String? = null) : PlayerEvent
    data class StatusEvent(val isPlaying: Boolean, val positionMs: Long, val durationMs: Long) : PlayerEvent
    data class PositionEvent(val positionMs: Long, val durationMs: Long) : PlayerEvent
    data class ResizedEvent(val width: Int, val height: Int) : PlayerEvent
    data class TimestampInvokedEvent(val startMs: Long, val endMs: Long, val type: SkipType) : PlayerEvent
    data class TimestampSkippedEvent(val startMs: Long, val endMs: Long) : PlayerEvent
    data class EpisodeSeekEvent(val episode: Int) : PlayerEvent
    data object VideoEndedEvent : PlayerEvent
    data object PlayerAttachedEvent : PlayerEvent
    data class SubtitlesUpdatedEvent(val count: Int) : PlayerEvent
}

data class VideoTrack(
    val width: Int,
    val height: Int,
    val index: Int,
    val id: String?,
    val bitrate: Int,
)

data class AudioTrack(
    val index: Int,
    val id: String?,
    val language: String?,
    val label: String?,
)

data class TextTrack(
    val index: Int,
    val id: String?,
    val language: String?,
    val label: String?,
)

data class CurrentTracks(
    val video: List<VideoTrack>,
    val audio: List<AudioTrack>,
    val text: List<TextTrack>,
)

/** Skip intro/OP stamps (port of utils/videoskip). */
enum class SkipType(val label: String) {
    Intro("Skip Intro"),
    Recap("Skip Recap"),
    Outro("Skip Outro"),
    MixedOp("Skip Op"),
    MixedEd("Skip Ed"),
    SkipEP("Skip Episode"),
}

data class SkipStamp(
    val type: SkipType,
    val startMs: Long,
    val endMs: Long,
    val label: String? = null,
)

enum class SubtitleStatus {
    IS_ACTIVE,
    REQUIRES_RELOAD,
    NOT_FOUND,
}

enum class SubtitleOrigin {
    URL,
    DOWNLOADED_FILE,
    EMBEDDED_IN_VIDEO,
}

@Serializable
data class SubtitleData(
    val originalName: String,
    val nameSuffix: String,
    val url: String,
    val origin: SubtitleOrigin,
    val mimeType: String,
    val headers: Map<String, String>,
    val languageCode: String?,
) {
    fun getId(): String = if (url.contains('|')) url else url + "|" + originalName

    val name: String get() = "$originalName $nameSuffix"

    fun matchesLanguageCode(langCode: String?): Boolean {
        if (langCode == null) return false
        return languageCode?.equals(langCode, ignoreCase = true) == true ||
            originalName.contains(langCode, ignoreCase = true)
    }

    companion object {
        const val SUBTITLE_MIME_TYPE = "text/vtt"
    }
}

object SubtitleHelper {
    /** Maps language names to ISO codes (subset of the Android helper). */
    fun langToIsoCode(language: String): String? {
        val map = mapOf(
            "english" to "en", "arabic" to "ar", "chinese" to "zh", "french" to "fr",
            "german" to "de", "hindi" to "hi", "italian" to "it", "japanese" to "ja",
            "korean" to "ko", "portuguese" to "pt", "russian" to "ru", "spanish" to "es",
            "turkish" to "tr", "bengali" to "bn", "dutch" to "nl", "polish" to "pl",
            "thai" to "th", "vietnamese" to "vi", "indonesian" to "id", "malay" to "ms",
            "swedish" to "sv", "norwegian" to "no", "danish" to "da", "finnish" to "fi",
            "greek" to "el", "hebrew" to "he", "hungarian" to "hu", "czech" to "cs",
            "romanian" to "ro", "ukrainian" to "uk", "persian" to "fa", "urdu" to "ur",
            "tamil" to "ta", "telugu" to "te", "javanese" to "jv", "marathi" to "mr",
        )
        return map[language.trim().lowercase()]
    }
}
