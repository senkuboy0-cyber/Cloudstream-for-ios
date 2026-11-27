package com.lagradost.cloudstream3

import kotlinx.serialization.Serializable

/**
 * The type of content a provider/media item represents.
 * Ported from the CloudStream Android app (library module MainAPI.kt).
 */
@Serializable
enum class TvType(val internalId: Int) {
    Movie(1),
    AnimeMovie(2),
    TvSeries(3),
    Cartoon(4),
    Anime(5),
    OVA(6),
    Torrent(7),
    Documentary(8),
    AsianDrama(9),
    Live(10),
    NSFW(11),
    Others(12),
    Music(13),
    AudioBook(14),
    CustomMedia(15),
    Audio(16),
    Podcast(17),
    Video(18);

    fun isMovieType(): Boolean =
        this == AnimeMovie || this == Live || this == Movie || this == Torrent || this == Video

    fun isAudioType(): Boolean =
        this == Audio || this == AudioBook || this == Music || this == Podcast

    fun isEpisodeBased(): Boolean =
        this == Anime || this == AsianDrama || this == Cartoon || this == TvSeries

    companion object {
        fun fromInternalId(id: Int?): TvType? =
            if (id == null) null else entries.firstOrNull { it.internalId == id }
    }
}

@Serializable
enum class ShowStatus {
    Completed,
    Ongoing,
}

@Serializable
enum class DubStatus(val id: Int) {
    None(-1),
    Dubbed(1),
    Subbed(0),
}

@Serializable
enum class ActorRole {
    Main,
    Supporting,
    Background,
}

enum class VPNStatus {
    None,
    Torrent,
    MightBeNeeded,
}

enum class ProviderType {
    MetaProvider,
    DirectProvider,
}

/** Names of the sync services a provider supports. */
enum class SyncIdName {
    AniList,
    MyAnimeList,
    Simkl,
    Kitsu,
    Tmdb,
    Imdb,
    Trakt,
    Shiro,
    LocalList,
}

@Serializable
data class Actor(
    val name: String,
    val image: String? = null,
)

@Serializable
data class ActorData(
    val actor: Actor,
    val role: ActorRole? = null,
    val roleString: String? = null,
    val voiceActor: Actor? = null,
)

@Serializable
data class TrailerData(
    val extractorUrl: String,
    val referer: String? = null,
    val raw: Boolean,
    val headers: Map<String, String> = emptyMap(),
)

@Serializable
data class NextAiring(
    val episode: Int,
    val unixTime: Long,
    val season: Int? = null,
)

@Serializable
data class SeasonData(
    val season: Int,
    val name: String? = null,
    val displaySeason: Int? = null,
)

/**
 * Search quality enum ported from the Android app.
 */
@Serializable
enum class SearchQuality(val value: Int?) {
    Cam(1),
    CamRip(2),
    CamRip2(3),
    HD(4),
    Hq(5),
    HqTv(6),
    Blueray(7),
    Blueray2(8),
    Blueray3(9),
    BluerayRay(10),
    DVD(11),
    OrugQuality(12),
    DVD2(13),
    DVD3(14),
    WebRip(15),
    WebRip2(16),
    Unknown(null);

    companion object {
        fun getQualityFromString(value: String?): SearchQuality? {
            return when (value?.trim()?.lowercase()) {
                "cam", "ts" -> Cam
                "camrip" -> CamRip
                "hd" -> HD
                "hq" -> Hq
                "hqt" -> HqTv
                "bluray", "blueray" -> Blueray
                "dvd" -> DVD
                "webrip" -> WebRip
                else -> null
            }
        }
    }
}
