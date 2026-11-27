package com.lagradost.cloudstream3.utils

import com.lagradost.cloudstream3.DubStatus
import com.lagradost.cloudstream3.Score
import com.lagradost.cloudstream3.SearchQuality
import com.lagradost.cloudstream3.TvType
import kotlinx.serialization.Serializable

/**
 * User data layer — port of the Android app utils/DataStoreHelper.kt.
 *
 * Keys and data classes match the Android app so behaviour (continue
 * watching, bookmarks, subscriptions, favorites, watch states) is identical.
 */
object DataStoreHelper {
    const val VIDEO_POS_DUR = "video_pos_dur"
    const val VIDEO_WATCH_STATE = "video_watch_state"
    const val RESULT_WATCH_STATE = "result_watch_state"
    const val RESULT_WATCH_STATE_DATA = "result_watch_state_data"
    const val RESULT_SUBSCRIBED_STATE_DATA = "result_subscribed_state_data"
    const val RESULT_FAVORITES_STATE_DATA = "result_favorites_state_data"
    const val RESULT_RESUME_WATCHING = "result_resume_watching_2"
    const val RESULT_EPISODE = "result_episode"
    const val RESULT_SEASON = "result_season"
    const val RESULT_DUB = "result_dub"
    const val USER_PINNED_PROVIDERS = "user_pinned_providers"
    const val USER_SELECTED_HOMEPAGE_API = "user_selected_homepage_api"

    /** Next episode becomes the resume target after this percent. */
    const val NEXT_WATCH_EPISODE_PERCENTAGE = 90
    const val MIN_POSITION_MS = 30_000L

    @Serializable
    data class PosDur(
        val position: Long,
        val duration: Long,
    ) {
        fun fixVisual(): PosDur {
            if (duration == 0L) return this
            if (position >= duration * 0.97) {
                return PosDur(0, duration)
            }
            return this
        }

        val percentage: Int
            get() = if (duration <= 0) 0 else ((position * 100) / duration).toInt().coerceIn(0, 100)
    }

    /** Bookmark status enum from the Android app (WatchType). */
    enum class WatchType(val internalId: Int) {
        WATCHING(0),
        COMPLETED(1),
        ONHOLD(2),
        DROPPED(3),
        PLANTOWATCH(4),
        NONE(5);

        companion object {
            fun fromInternalId(id: Int?): WatchType =
                entries.firstOrNull { it.internalId == id } ?: NONE
        }
    }

    @Serializable
    data class BookmarkedData(
        val bookmarkedTime: Long,
        val id: Int?,
        val latestUpdatedTime: Long,
        val name: String,
        val url: String,
        val apiName: String,
        var type: TvType? = null,
        var posterUrl: String? = null,
        val year: Int? = null,
        var quality: SearchQuality? = null,
        var posterHeaders: Map<String, String>? = null,
        val score: Score? = null,
        val tags: List<String>? = null,
    )

    @Serializable
    data class SubscribedData(
        val subscribedTime: Long,
        val id: Int?,
        val latestUpdatedTime: Long,
        val name: String,
        val url: String,
        val apiName: String,
        var type: TvType? = null,
        var posterUrl: String? = null,
        val year: Int? = null,
        var quality: SearchQuality? = null,
        var posterHeaders: Map<String, String>? = null,
        val score: Score? = null,
        val tags: List<String>? = null,
    )

    @Serializable
    data class FavoritesData(
        val favoritesTime: Long,
        val id: Int?,
        val latestUpdatedTime: Long,
        val name: String,
        val url: String,
        val apiName: String,
        var type: TvType? = null,
        var posterUrl: String? = null,
        val year: Int? = null,
        var quality: SearchQuality? = null,
        var posterHeaders: Map<String, String>? = null,
        val score: Score? = null,
        val tags: List<String>? = null,
    )

    @Serializable
    data class ResumeWatchingResult(
        val name: String,
        val url: String,
        val apiName: String,
        var type: TvType? = null,
        var posterUrl: String? = null,
        val watchPos: PosDur? = null,
        val id: Int? = null,
        val parentId: Int? = null,
        val episode: Int? = null,
        val season: Int? = null,
        val isFromDownload: Boolean = false,
        var quality: SearchQuality? = null,
        var posterHeaders: Map<String, String>? = null,
        val score: Score? = null,
    )

    // ------------------------------------------------------------------
    // Key helpers
    // ------------------------------------------------------------------

    private fun idKey(prefix: String, id: Int?): String = "$prefix/$id"

    // --- Video position / resume ---

    fun setViewPos(id: Int?, episodeId: Int?, pos: Long, duration: Long) {
        if (id == null || episodeId == null) return
        val fixed = PosDur(pos, duration).fixVisual()
        if (fixed.position < MIN_POSITION_MS) {
            removeViewPos(id, episodeId)
            return
        }
        DataStore.setKey(idKey(VIDEO_POS_DUR, id) + "/$episodeId", fixed)
    }

    fun removeViewPos(id: Int?, episodeId: Int?) {
        if (id == null || episodeId == null) return
        DataStore.removeKey(idKey(VIDEO_POS_DUR, id) + "/$episodeId")
    }

    fun getViewPos(id: Int?, episodeId: Int?): PosDur? {
        if (id == null || episodeId == null) return null
        return DataStore.getKey(idKey(VIDEO_POS_DUR, id) + "/$episodeId", null)
    }

    // --- Continue watching ---

    fun setLastWatched(
        parentId: Int?,
        episodeId: Int?,
        episode: Int?,
        season: Int?,
        isFromDownload: Boolean = false,
        updateTime: Long = TimeUtils.currentTimeMillis(),
        resumeWatchingResult: ResumeWatchingResult? = null,
    ) {
        if (parentId == null) return
        val data = resumeWatchingResult ?: return
        val updated = data.copy(
            parentId = parentId,
            episode = episode,
            season = season,
            isFromDownload = isFromDownload,
            watchPos = data.watchPos?.fixVisual(),
        )
        DataStore.setKey("$RESULT_RESUME_WATCHING/$parentId", updateTime)
        DataStore.setKey(idKey(RESULT_RESUME_WATCHING, parentId), updated)
    }

    fun getLastWatched(id: Int?): ResumeWatchingResult? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_RESUME_WATCHING, id), null)
    }

    fun getResumeItems(): List<ResumeWatchingResult> {
        return DataStore.getKeys(RESULT_RESUME_WATCHING)
            .mapNotNull { key ->
                key.toIntOrNull()?.let { getLastWatched(it) }
            }
            .sortedByDescending { getLastWatched(it.parentId)?.let { _ -> it.parentId ?: 0 } ?: 0 }
    }

    fun deleteResume(parentId: Int) {
        DataStore.removeKey(idKey(RESULT_RESUME_WATCHING, parentId))
    }

    /** Advances the resume pointer to the next episode after >= 90% watched. */
    fun setViewPosAndResume(
        id: Int,
        position: Long,
        duration: Long,
        currentEpisode: Int?,
        nextEpisode: Int?,
        resumeData: ResumeWatchingResult?,
    ) {
        setViewPos(id, currentEpisode, position, duration)
        val percent = if (duration <= 0) 0 else ((position * 100) / duration).toInt()
        if (percent >= NEXT_WATCH_EPISODE_PERCENTAGE) {
            if (nextEpisode != null && resumeData != null) {
                setLastWatched(
                    parentId = id,
                    episodeId = nextEpisode,
                    episode = currentEpisode?.plus(1),
                    season = resumeData.season,
                    resumeWatchingResult = resumeData,
                )
            } else {
                deleteResume(id)
            }
        } else if (resumeData != null) {
            setLastWatched(
                parentId = id,
                episodeId = currentEpisode,
                episode = currentEpisode,
                season = resumeData.season,
                resumeWatchingResult = resumeData.copy(
                    watchPos = PosDur(position, duration),
                ),
            )
        }
    }

    // --- Watch states ---

    fun getVideoWatchState(id: Int?, episodeId: Int?): Int {
        if (id == null || episodeId == null) return 0
        return DataStore.getKey(idKey(VIDEO_WATCH_STATE, id) + "/$episodeId", 0) ?: 0
    }

    fun setVideoWatchState(id: Int?, episodeId: Int?, state: Int) {
        if (id == null || episodeId == null) return
        DataStore.setKey(idKey(VIDEO_WATCH_STATE, id) + "/$episodeId", state)
    }

    fun getResultWatchState(id: Int?): WatchType {
        if (id == null) return WatchType.NONE
        return WatchType.fromInternalId(DataStore.getKey(idKey(RESULT_WATCH_STATE, id), WatchType.NONE.internalId))
    }

    fun setResultWatchState(id: Int?, status: Int?) {
        if (id == null) return
        DataStore.setKey(idKey(RESULT_WATCH_STATE, id), status)
    }

    // --- Bookmarks / subscriptions / favorites ---

    private fun putLibraryData(
        prefix: String,
        id: Int?,
        data: Any,
    ) {
        if (id == null) return
        DataStore.setKey(idKey(prefix, id), data)
    }

    fun setBookmarkedData(id: Int?, data: BookmarkedData) = putLibraryData(RESULT_WATCH_STATE_DATA, id, data)

    fun getBookmarkedData(id: Int?): BookmarkedData? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_WATCH_STATE_DATA, id), null)
    }

    fun getAllBookmarkedData(): List<BookmarkedData> =
        DataStore.getKeys(RESULT_WATCH_STATE_DATA).mapNotNull { key ->
            key.toIntOrNull()?.let { getBookmarkedData(it) }
        }.sortedByDescending { it.bookmarkedTime }

    fun removeBookmarkedData(id: Int?) {
        if (id == null) return
        DataStore.removeKey(idKey(RESULT_WATCH_STATE_DATA, id))
    }

    fun setSubscribedData(id: Int?, data: SubscribedData) = putLibraryData(RESULT_SUBSCRIBED_STATE_DATA, id, data)

    fun getSubscribedData(id: Int?): SubscribedData? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_SUBSCRIBED_STATE_DATA, id), null)
    }

    fun getAllSubscribedData(): List<SubscribedData> =
        DataStore.getKeys(RESULT_SUBSCRIBED_STATE_DATA).mapNotNull { key ->
            key.toIntOrNull()?.let { getSubscribedData(it) }
        }.sortedByDescending { it.subscribedTime }

    fun removeSubscribedData(id: Int?) {
        if (id == null) return
        DataStore.removeKey(idKey(RESULT_SUBSCRIBED_STATE_DATA, id))
    }

    fun setFavoritesData(id: Int?, data: FavoritesData) = putLibraryData(RESULT_FAVORITES_STATE_DATA, id, data)

    fun getFavoritesData(id: Int?): FavoritesData? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_FAVORITES_STATE_DATA, id), null)
    }

    fun getAllFavoritesData(): List<FavoritesData> =
        DataStore.getKeys(RESULT_FAVORITES_STATE_DATA).mapNotNull { key ->
            key.toIntOrNull()?.let { getFavoritesData(it) }
        }.sortedByDescending { it.favoritesTime }

    fun removeFavoritesData(id: Int?) {
        if (id == null) return
        DataStore.removeKey(idKey(RESULT_FAVORITES_STATE_DATA, id))
    }

    // --- Last selected episode/season per result ---

    fun setResultSeason(id: Int?, season: Int?) {
        if (id == null) return
        DataStore.setKey(idKey(RESULT_SEASON, id), season)
    }

    fun getResultSeason(id: Int?): Int? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_SEASON, id), null)
    }

    fun setResultEpisode(id: Int?, episode: Int?) {
        if (id == null) return
        DataStore.setKey(idKey(RESULT_EPISODE, id), episode)
    }

    fun getResultEpisode(id: Int?): Int? {
        if (id == null) return null
        return DataStore.getKey(idKey(RESULT_EPISODE, id), null)
    }

    fun setResultDub(id: Int?, dubStatus: DubStatus?) {
        if (id == null) return
        DataStore.setKey(idKey(RESULT_DUB, id), dubStatus?.id)
    }

    fun getResultDub(id: Int?): DubStatus? {
        if (id == null) return null
        val idValue = DataStore.getKey(idKey(RESULT_DUB, id), -1) ?: -1
        return DubStatus.entries.firstOrNull { it.id == idValue }
    }

    // --- Pinned providers ---

    fun getPinnedProviders(): List<String> =
        DataStore.getKey(USER_PINNED_PROVIDERS, listOf<String>()) ?: emptyList()

    fun setPinnedProviders(providers: List<String>) {
        DataStore.setKey(USER_PINNED_PROVIDERS, providers)
    }
}
