package com.lagradost.cloudstream3.ui

import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.SearchResponse
import com.lagradost.cloudstream3.TvType
import kotlinx.serialization.Serializable

enum class VideoWatchState {
    None,
    Watched,
}

const val START_ACTION_RESUME_LATEST = 1
const val START_ACTION_LOAD_EP = 2

/**
 * Episode model the player and result screen operate on — port of
 * ResultEpisode from the Android app ui/result/ResultFragment.kt.
 */
@Serializable
data class ResultEpisode(
    val headerName: String,
    val name: String?,
    val poster: String?,
    val episode: Int,
    val seasonIndex: Int?,
    val season: Int?,
    val data: String,
    val apiName: String,
    val id: Int,
    val index: Int,
    val position: Long,
    val duration: Long,
    val score: com.lagradost.cloudstream3.Score?,
    val description: String?,
    val isFiller: Boolean?,
    val tvType: TvType,
    val parentId: Int,
    val videoWatchState: VideoWatchState,
    val totalEpisodeIndex: Int? = null,
    val airDate: Long? = null,
    val runTime: Int? = null,
    val seasonData: com.lagradost.cloudstream3.SeasonData? = null,
) {
    fun getRealPosition(): Long = if (position >= duration * 0.95) 0L else position

    fun getDisplayPosition(): Long = if (position >= duration * 0.95) 0L else position

    fun getWatchProgress(): Double =
        if (duration <= 0) 0.0 else (position.toDouble() / duration.toDouble()).coerceIn(0.0, 1.0)

    fun getVideoWatchStateBool(): Boolean = videoWatchState == VideoWatchState.Watched
}

/**
 * Builds a ResultEpisode from a provider Episode, injecting the saved
 * watch position and state (port of buildResultEpisode).
 */
fun buildResultEpisode(
    headerName: String,
    name: String?,
    poster: String?,
    episode: Int,
    seasonIndex: Int?,
    season: Int?,
    data: String,
    apiName: String,
    index: Int,
    parentResponse: LoadResponseContainer,
    tvType: TvType,
    score: com.lagradost.cloudstream3.Score?,
    description: String?,
    isFiller: Boolean?,
    totalEpisodeIndex: Int? = null,
    airDate: Long? = null,
    runTime: Int? = null,
    seasonData: com.lagradost.cloudstream3.SeasonData? = null,
): ResultEpisode {
    val parentId = parentResponse.id
    val episodeId = data.hashCode()
    val saved = com.lagradost.cloudstream3.utils.DataStoreHelper.getViewPos(parentId, episodeId)
    val watchState =
        if (com.lagradost.cloudstream3.utils.DataStoreHelper.getVideoWatchState(parentId, episodeId) == 1) {
            VideoWatchState.Watched
        } else {
            VideoWatchState.None
        }

    return ResultEpisode(
        headerName = headerName,
        name = name,
        poster = poster,
        episode = episode,
        seasonIndex = seasonIndex,
        season = season,
        data = data,
        apiName = apiName,
        id = episodeId,
        index = index,
        position = saved?.position ?: 0L,
        duration = saved?.duration ?: 0L,
        score = score,
        description = description,
        isFiller = isFiller,
        tvType = tvType,
        parentId = parentId,
        videoWatchState = watchState,
        totalEpisodeIndex = totalEpisodeIndex,
        airDate = airDate,
        runTime = runTime,
        seasonData = seasonData,
    )
}

/** Lightweight container carrying the parent result id + title. */
class LoadResponseContainer(
    val id: Int,
    val name: String,
) {
    companion object {
        fun from(url: String, name: String): LoadResponseContainer =
            LoadResponseContainer((url + name).hashCode(), name)
    }
}

/** Sorts episodes the way the Android result screen does. */
fun sortEpisodes(episodes: List<Episode>): List<Episode> {
    return episodes.sortedWith(
        compareBy({ it.season ?: 1 }, { it.episode ?: 0 })
    )
}

/** Maps provider episodes to ResultEpisodes for the UI. */
fun mapEpisodes(
    responseUrl: String,
    responseName: String,
    apiName: String,
    tvType: TvType,
    episodes: List<Episode>,
): List<ResultEpisode> {
    val container = LoadResponseContainer.from(responseUrl, responseName)
    return sortEpisodes(episodes).mapIndexed { index, ep ->
        buildResultEpisode(
            headerName = responseName,
            name = ep.name ?: "Episode ${ep.episode ?: (index + 1)}",
            poster = ep.posterUrl,
            episode = ep.episode ?: (index + 1),
            seasonIndex = ep.season?.let { s -> episodes.mapNotNull { it.season }.distinct().sorted().indexOf(s) },
            season = ep.season,
            data = ep.data,
            apiName = apiName,
            index = index,
            parentResponse = container,
            tvType = tvType,
            score = ep.score,
            description = ep.description,
            isFiller = null,
            airDate = ep.date,
            runTime = ep.runTime,
        )
    }
}

/** Title-casing / episode naming helper from the Android UI. */
fun SearchResponse.toResultCardTitle(): String = name
