package com.lagradost.cloudstream3

import com.lagradost.cloudstream3.network.WebViewBridge
import com.lagradost.cloudstream3.network.WebViewResolver
import com.lagradost.cloudstream3.network.WebViewResolverHandler
import com.lagradost.cloudstream3.mvvm.Resource
import com.lagradost.cloudstream3.providers.TestProvider
import com.lagradost.cloudstream3.settings.AppSettings
import com.lagradost.cloudstream3.ui.APIRepository
import com.lagradost.cloudstream3.ui.sortEpisodes
import com.lagradost.cloudstream3.ui.valueOrNull
import com.lagradost.cloudstream3.utils.DataStoreHelper
import com.lagradost.cloudstream3.utils.ExtractorApi
import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.SubtitleFile
import com.lagradost.cloudstream3.utils.TimeUtils
import com.lagradost.cloudstream3.utils.logError
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

/**
 * App constants (mirrors BuildConfig of the Android app).
 */
object AppInfo {
    const val APP_NAME = "CloudStream"
    const val APP_VERSION = "4.9.1"
    const val APP_VERSION_CODE = 68
    const val GITHUB_OWNER = "senkuboy0-cyber"
    const val GITHUB_REPO = "Cloudstream-for-ios"
    const val GITHUB_URL = "https://github.com/senkuboy0-cyber/Cloudstream-for-ios"
}

/**
 * Aggregated home page rows for the UI.
 */
data class HomeRow(
    val title: String,
    val apiName: String,
    val items: List<SearchResponse>,
    val isHorizontalImages: Boolean,
)

data class HomeRowsResult(
    val rows: List<HomeRow>,
    val errors: List<String>,
)

/**
 * Result of resolving all playable links + subtitles for one episode/movie.
 */
data class MediaLinksResult(
    val links: List<ExtractorLink>,
    val subtitles: List<SubtitleFile>,
)

/** Swift-friendly load result (avoids generic Resource in ObjC export). */
data class LoadResultValue(
    val response: LoadResponse?,
    val error: String?,
    val isNetworkError: Boolean,
)

/** Swift-friendly search result. */
data class SearchResult(
    val items: List<SearchResponse>,
)

/** Uniform card for the library screens (bookmarks/subscriptions/favorites). */
data class LibraryCard(
    val name: String,
    val url: String,
    val apiName: String,
    val posterUrl: String?,
    val typeInternalId: Int,
    val time: Long,
)

/** Continue-watching card for the home screen. */
data class ResumeCard(
    val name: String,
    val url: String,
    val apiName: String,
    val posterUrl: String?,
    val parentId: Int,
    val id: Int,
    val episode: Int,
    val season: Int,
    val positionMs: Long,
    val durationMs: Long,
)

/** Episode row for the result screen. */
data class EpisodeCard(
    val data: String,
    val name: String,
    val season: Int,
    val episode: Int,
    val posterUrl: String?,
    val index: Int,
    val watched: Boolean,
    val progressPercent: Int,
    val episodeId: Int,
    val parentId: Int,
)

data class EpisodeCards(
    val items: List<EpisodeCard>,
)

/**
 * The main facade the iOS app talks to. One instance is created by the Swift
 * side via `createCloudStreamApi()` and used for everything: home, search,
 * loading results, playback, library data and settings.
 *
 * All methods that the Swift UI calls are deliberately non-generic with
 * primitive parameters so they bridge cleanly through the Objective-C
 * framework export.
 */
class CloudStreamApi {
    val settings: AppSettings = AppSettings()

    init {
        registerBuiltinProviders()
    }

    // ------------------------------------------------------------------
    // Providers
    // ------------------------------------------------------------------

    fun providerNames(): List<String> = APIHolder.allProviders.map { it.name }

    fun isProviderEnabled(providerName: String): Boolean = settings.isProviderEnabled(providerName)

    fun setProviderEnabled(providerName: String, enabled: Boolean) =
        settings.setProviderEnabled(providerName, enabled)

    /**
     * Loads the aggregated home page of every enabled provider.
     * Rows are tagged with the provider name, exactly like the Android home.
     */
    suspend fun getHomeRows(): HomeRowsResult = coroutineScope {
        val errors = mutableListOf<String>()
        val providers = APIHolder.allProviders
            .filter { settings.isProviderEnabled(it.name) && it.hasMainPage }
            .map { APIRepository(it) }

        val responses = providers.map { repo ->
            async {
                try {
                    repo.getMainPage(1)
                } catch (t: Throwable) {
                    logError(t)
                    null
                }
            }
        }.awaitAll()

        val rows = mutableListOf<HomeRow>()
        responses.forEachIndexed { index, resource ->
            val repo = providers.getOrNull(index) ?: return@forEachIndexed
            val value = resource?.valueOrNull()
            if (value == null) {
                errors.add(repo.name)
            }
            value?.forEach { page ->
                page?.items?.forEach { list ->
                    rows.add(
                        HomeRow(
                            title = list.name,
                            apiName = list.apiName ?: list.list.firstOrNull()?.apiName ?: repo.name,
                            items = list.list,
                            isHorizontalImages = list.isHorizontalImages,
                        ),
                    )
                }
            }
        }

        HomeRowsResult(rows, errors)
    }

    /** Searches across all enabled providers (like the Android search). */
    suspend fun searchAll(query: String): SearchResult = coroutineScope {
        val providers = APIHolder.allProviders
            .filter { settings.isProviderEnabled(it.name) }
            .map { APIRepository(it) }

        val items = providers.map { repo ->
            async {
                try {
                    repo.search(query, 1).valueOrNull()?.items ?: emptyList()
                } catch (t: Throwable) {
                    logError(t)
                    emptyList<SearchResponse>()
                }
            }
        }.awaitAll().flatten()

        SearchResult(items)
    }

    suspend fun quickSearchAll(query: String): SearchResult {
        val api = APIHolder.allProviders.firstOrNull { settings.isProviderEnabled(it.name) && it.hasQuickSearch }
        return try {
            SearchResult(api?.quickSearch(query) ?: emptyList())
        } catch (t: Throwable) {
            logError(t)
            SearchResult(emptyList())
        }
    }

    /**
     * Loads a single result page (movie / series details).
     * Returns a Resource so the Swift UI can show loading/error states.
     */
    suspend fun loadResult(url: String, apiName: String): Resource<LoadResponse> {
        val api = APIHolder.getApiFromNameNull(apiName)
            ?: return Resource.Failure(false, "Provider $apiName not found")
        return APIRepository(api).load(url)
    }

    /** Swift-friendly variant of [loadResult] without generics. */
    suspend fun loadResultValue(url: String, apiName: String): LoadResultValue {
        return when (val result = loadResult(url, apiName)) {
            is Resource.Success -> LoadResultValue(result.value, null, false)
            is Resource.Failure -> LoadResultValue(null, result.errorString, result.isNetworkError)
            is Resource.Loading -> LoadResultValue(null, null, false)
        }
    }

    /**
     * Resolves all playable links and subtitles for a movie / episode.
     */
    suspend fun loadMedia(url: String, apiName: String, episodeData: String): MediaLinksResult {
        val api = APIHolder.getApiFromNameNull(apiName)
        val links = mutableListOf<ExtractorLink>()
        val subtitles = mutableListOf<SubtitleFile>()

        if (api != null) {
            try {
                api.loadLinks(
                    data = episodeData,
                    isCasting = false,
                    subtitleCallback = { subtitles.add(it) },
                    callback = { links.add(it) },
                )
            } catch (t: Throwable) {
                logError(t)
            }
        }

        // Fall back to built-in extractors on the raw url.
        if (links.isEmpty() && episodeData.startsWith("http")) {
            try {
                ExtractorApi.loadExtractor(
                    episodeData,
                    api?.mainUrl,
                    { subtitles.add(it) },
                    { links.add(it) },
                )
            } catch (t: Throwable) {
                logError(t)
            }
        }

        return MediaLinksResult(
            links = sortUrlsByQuality(links),
            subtitles = subtitles,
        )
    }

    // ------------------------------------------------------------------
    // Library (bookmarks / subscriptions / favorites) — synchronous ops
    // backed by NSUserDefaults through the shared DataStore.
    // ------------------------------------------------------------------

    private fun libraryId(url: String, apiName: String): Int = (url + apiName).hashCode()

    fun getBookmarks(): List<DataStoreHelper.BookmarkedData> =
        DataStoreHelper.getAllBookmarkedData()

    fun toggleBookmark(
        name: String,
        url: String,
        apiName: String,
        typeInternalId: Int,
        posterUrl: String?,
        year: Int,
    ): Boolean {
        val id = libraryId(url, apiName)
        return if (DataStoreHelper.getBookmarkedData(id) != null) {
            DataStoreHelper.removeBookmarkedData(id)
            false
        } else {
            DataStoreHelper.setBookmarkedData(
                id,
                DataStoreHelper.BookmarkedData(
                    bookmarkedTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    id = id,
                    latestUpdatedTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    name = name,
                    url = url,
                    apiName = apiName,
                    type = TvType.fromInternalId(typeInternalId),
                    posterUrl = posterUrl,
                    year = if (year == 0) null else year,
                ),
            )
            true
        }
    }

    fun removeBookmark(url: String, apiName: String): Boolean {
        val id = libraryId(url, apiName)
        val existed = DataStoreHelper.getBookmarkedData(id) != null
        DataStoreHelper.removeBookmarkedData(id)
        return existed
    }

    fun isBookmarked(url: String, apiName: String): Boolean {
        return DataStoreHelper.getBookmarkedData(libraryId(url, apiName)) != null
    }

    fun getSubscriptions(): List<DataStoreHelper.SubscribedData> =
        DataStoreHelper.getAllSubscribedData()

    fun toggleSubscription(
        name: String,
        url: String,
        apiName: String,
        typeInternalId: Int,
        posterUrl: String?,
        year: Int,
    ): Boolean {
        val id = libraryId(url, apiName)
        return if (DataStoreHelper.getSubscribedData(id) != null) {
            DataStoreHelper.removeSubscribedData(id)
            false
        } else {
            DataStoreHelper.setSubscribedData(
                id,
                DataStoreHelper.SubscribedData(
                    subscribedTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    id = id,
                    latestUpdatedTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    name = name,
                    url = url,
                    apiName = apiName,
                    type = TvType.fromInternalId(typeInternalId),
                    posterUrl = posterUrl,
                    year = if (year == 0) null else year,
                ),
            )
            true
        }
    }

    fun removeSubscription(url: String, apiName: String): Boolean {
        val id = libraryId(url, apiName)
        val existed = DataStoreHelper.getSubscribedData(id) != null
        DataStoreHelper.removeSubscribedData(id)
        return existed
    }

    fun getFavorites(): List<DataStoreHelper.FavoritesData> =
        DataStoreHelper.getAllFavoritesData()

    fun toggleFavorite(
        name: String,
        url: String,
        apiName: String,
        typeInternalId: Int,
        posterUrl: String?,
        year: Int,
    ): Boolean {
        val id = libraryId(url, apiName)
        return if (DataStoreHelper.getFavoritesData(id) != null) {
            DataStoreHelper.removeFavoritesData(id)
            false
        } else {
            DataStoreHelper.setFavoritesData(
                id,
                DataStoreHelper.FavoritesData(
                    favoritesTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    id = id,
                    latestUpdatedTime = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis(),
                    name = name,
                    url = url,
                    apiName = apiName,
                    type = TvType.fromInternalId(typeInternalId),
                    posterUrl = posterUrl,
                    year = if (year == 0) null else year,
                ),
            )
            true
        }
    }

    fun setWatchState(url: String, apiName: String, stateInternalId: Int) {
        DataStoreHelper.setResultWatchState(libraryId(url, apiName), stateInternalId)
    }

    fun getWatchStateInternalId(url: String, apiName: String): Int {
        return DataStoreHelper.getResultWatchState(libraryId(url, apiName)).internalId
    }

    // ------------------------------------------------------------------
    // Continue watching / progress
    // ------------------------------------------------------------------

    fun getResumeList(): List<DataStoreHelper.ResumeWatchingResult> =
        DataStoreHelper.getResumeItems()

    fun saveResumeProgress(
        name: String,
        url: String,
        apiName: String,
        typeInternalId: Int,
        posterUrl: String?,
        parentId: Int,
        episode: Int,
        season: Int,
        positionMs: Long,
        durationMs: Long,
    ) {
        val resume = DataStoreHelper.ResumeWatchingResult(
            name = name,
            url = url,
            apiName = apiName,
            type = TvType.fromInternalId(typeInternalId),
            posterUrl = posterUrl,
            watchPos = DataStoreHelper.PosDur(positionMs, durationMs),
            id = libraryId(url, apiName),
            parentId = parentId,
            episode = if (episode == 0) null else episode,
            season = if (season == 0) null else season,
        )
        DataStoreHelper.setLastWatched(
            parentId = parentId,
            episodeId = null,
            episode = if (episode == 0) null else episode,
            season = if (season == 0) null else season,
            resumeWatchingResult = resume,
        )
    }

    fun clearResume(parentId: Int) {
        DataStoreHelper.deleteResume(parentId)
    }

    fun saveViewPos(parentId: Int, episodeId: Int, positionMs: Long, durationMs: Long) {
        DataStoreHelper.setViewPos(parentId, episodeId, positionMs, durationMs)
    }

    fun getViewPos(parentId: Int, episodeId: Int): DataStoreHelper.PosDur? {
        return DataStoreHelper.getViewPos(parentId, episodeId)
    }

    fun getEpisodeWatchState(parentId: Int, episodeId: Int): Int {
        return DataStoreHelper.getVideoWatchState(parentId, episodeId)
    }

    fun setEpisodeWatched(parentId: Int, episodeId: Int, watched: Boolean) {
        DataStoreHelper.setVideoWatchState(parentId, episodeId, if (watched) 1 else 0)
    }

    fun getResultSeason(parentId: Int): Int {
        return DataStoreHelper.getResultSeason(parentId) ?: 1
    }

    fun setResultSeason(parentId: Int, season: Int) {
        DataStoreHelper.setResultSeason(parentId, season)
    }

    fun getResultEpisode(parentId: Int): Int {
        return DataStoreHelper.getResultEpisode(parentId) ?: 1
    }

    fun setResultEpisode(parentId: Int, episode: Int) {
        DataStoreHelper.setResultEpisode(parentId, episode)
    }

    /**
     * Sorts episodes the way the result screen does and returns them.
     * (Kept here so Swift receives plain Kotlin objects.)
     */
    fun sortEpisodeList(episodes: List<Episode>): List<Episode> = sortEpisodes(episodes)

    // ------------------------------------------------------------------
    // Swift-safe helper accessors (avoid nullable enums / boxed Ints in ObjC)
    // ------------------------------------------------------------------

    fun searchResponseTypeInternalId(item: SearchResponse): Int = item.type?.internalId ?: 0

    fun searchResponseScoreLabel(item: SearchResponse): String? = item.score?.to10String(1)

    fun searchResponseQualityLabel(item: SearchResponse): String? {
        val quality = item.quality ?: return null
        return quality.value?.let { "${it}p" } ?: quality.name
    }

    fun loadResponseTypeInternalId(resp: LoadResponse): Int = resp.type.internalId

    fun loadResponseScoreLabel(resp: LoadResponse): String? = resp.score?.to10String(1)

    /** Swift-facing accessors for the load answer's primitive metadata. */
    fun loadResponseYear(resp: LoadResponse): Int? = resp.year

    fun loadResponseDurationMinutes(resp: LoadResponse): Int? = resp.duration?.takeIf { it > 0 }

    fun loadResponseContentRating(resp: LoadResponse): String? =
        resp.contentRating?.takeIf { it.isNotBlank() }

    /** True when the show is marked completed. */
    fun loadResponseIsEnded(resp: LoadResponse): Boolean =
        (resp as? TvSeriesLoadResponse)?.showStatus == ShowStatus.Completed

    /** Composes the "2023 • 1h 32m • 8.5" meta line fully in Kotlin. */
    fun loadResponseMetaLine(resp: LoadResponse): String? {
        val parts = mutableListOf<String>()
        resp.year?.let { parts.add(it.toString()) }
        resp.duration?.let { if (it > 0) parts.add("${it / 60}h ${it % 60}m") }
        resp.contentRating?.let { if (it.isNotBlank()) parts.add(it) }
        resp.score?.let { parts.add(it.to10String(1) + "/10") }
        return if (parts.isEmpty()) null else parts.joinToString(" • ")
    }

    fun isDashLink(link: ExtractorLink): Boolean = link.type == com.lagradost.cloudstream3.utils.ExtractorLinkType.DASH

    /** Swift-facing quality accessor. Primitive `open var` overrides are not
     * reliably exported through the ObjC bridge, so Swift reads the quality
     * through this helper instead of the property directly. */
    fun extractorLinkQuality(link: ExtractorLink): Int = link.quality

    /** Converts provider episodes to uniform episode cards (with watch state). */
    fun episodeCards(
        responseUrl: String,
        responseName: String,
        apiName: String,
        episodes: List<Episode>,
    ): EpisodeCards {
        val parentId = (responseUrl + responseName).hashCode()
        val sorted = sortEpisodes(episodes)
        val cards = sorted.mapIndexed { index, ep ->
            val episodeId = ep.data.hashCode()
            val saved = DataStoreHelper.getViewPos(parentId, episodeId)
            val watched = DataStoreHelper.getVideoWatchState(parentId, episodeId) == 1
            EpisodeCard(
                data = ep.data,
                name = ep.name ?: "Episode ${ep.episode ?: (index + 1)}",
                season = ep.season ?: 1,
                episode = ep.episode ?: (index + 1),
                posterUrl = ep.posterUrl,
                index = index,
                watched = watched,
                progressPercent = saved?.percentage ?: 0,
                episodeId = episodeId,
                parentId = parentId,
            )
        }
        return EpisodeCards(cards)
    }

    fun getBookmarkCards(): List<LibraryCard> {
        return DataStoreHelper.getAllBookmarkedData().map {
            LibraryCard(
                name = it.name,
                url = it.url,
                apiName = it.apiName,
                posterUrl = it.posterUrl,
                typeInternalId = it.type?.internalId ?: 0,
                time = it.bookmarkedTime,
            )
        }
    }

    fun getSubscriptionCards(): List<LibraryCard> {
        return DataStoreHelper.getAllSubscribedData().map {
            LibraryCard(
                name = it.name,
                url = it.url,
                apiName = it.apiName,
                posterUrl = it.posterUrl,
                typeInternalId = it.type?.internalId ?: 0,
                time = it.subscribedTime,
            )
        }
    }

    fun getFavoriteCards(): List<LibraryCard> {
        return DataStoreHelper.getAllFavoritesData().map {
            LibraryCard(
                name = it.name,
                url = it.url,
                apiName = it.apiName,
                posterUrl = it.posterUrl,
                typeInternalId = it.type?.internalId ?: 0,
                time = it.favoritesTime,
            )
        }
    }

    fun getResumeCards(): List<ResumeCard> {
        return DataStoreHelper.getResumeItems().map {
            ResumeCard(
                name = it.name,
                url = it.url,
                apiName = it.apiName,
                posterUrl = it.posterUrl,
                parentId = it.parentId ?: 0,
                id = it.id ?: 0,
                episode = it.episode ?: 0,
                season = it.season ?: 0,
                positionMs = it.watchPos?.position ?: 0,
                durationMs = it.watchPos?.duration ?: 0,
            )
        }
    }

    // ------------------------------------------------------------------
    // Search history (same "\u{1}" separated storage as the Android app)
    // ------------------------------------------------------------------

    fun searchHistory(): List<String> {
        val raw = com.lagradost.cloudstream3.utils.DataStore.store.getString("search_history_key") ?: return emptyList()
        return raw.split("\u0001").filter { it.isNotBlank() }
    }

    fun addSearchHistory(query: String) {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return
        val current = searchHistory().filter { it != trimmed }
        val updated = (listOf(trimmed) + current).take(20)
        com.lagradost.cloudstream3.utils.DataStore.store.putString("search_history_key", updated.joinToString("\u0001"))
    }

    fun clearSearchHistory() {
        com.lagradost.cloudstream3.utils.DataStore.removeKey("search_history_key")
    }

    /** Stable parent id for a result page (same hash scheme as episodes). */
    fun parentIdFor(url: String, name: String): Int = (url + name).hashCode()
}

/** Sorts links by quality (highest first) — mirrors utils.sortUrls. */
private fun sortUrlsByQuality(links: List<ExtractorLink>): List<ExtractorLink> {
    return links.sortedByDescending { it.quality }
}

/**
 * Registers the providers compiled into the app.
 *
 * On iOS, CloudStream extensions (.cs3 DEX files) cannot be loaded at
 * runtime — Apple does not allow dynamic code loading. Instead, providers
 * are compiled into the binary using the exact same MainAPI interface.
 * See docs/EXTENSIONS.md for details.
 */
fun registerBuiltinProviders() {
    APIHolder.addProvider(TestProvider())
    APIHolder.initAll()
}

/**
 * Creates the shared API instance. The Swift app calls this once:
 * `let api = ApiKt.createCloudStreamApi()`
 */
fun createCloudStreamApi(): CloudStreamApi {
    registerBuiltinProviders()
    return CloudStreamApi()
}

/**
 * The Swift app registers its WKWebView-based resolver at startup:
 * `ApiKt.setWebViewResolverHandler(handler)`
 */
fun setWebViewResolverHandler(handler: WebViewResolverHandler?) {
    WebViewBridge.handler = handler
}

/** Lets Swift report the WKWebView user agent to the Kotlin layer. */
fun setWebViewUserAgent(userAgent: String?) {
    WebViewResolver.webViewUserAgent = userAgent
}

/** Initializes the runtime (idempotent — safe to call again).
 *
 * Named `setup...` on purpose: ObjC methods whose selector starts with
 * "init" belong to the Objective-C initializer method family and are not
 * importable as plain members of ApiKt from Swift.
 */
fun setupCloudStreamRuntime() {
    registerBuiltinProviders()
}

// ---------------------------------------------------------------------------
// Swift-friendly app constants (const vals inside objects are not reliably
// exported through the ObjC bridge, so top-level functions are used).
// ---------------------------------------------------------------------------

fun appVersionName(): String = AppInfo.APP_VERSION
fun appGithubOwner(): String = AppInfo.GITHUB_OWNER
fun appGithubRepo(): String = AppInfo.GITHUB_REPO
fun appGithubUrl(): String = AppInfo.GITHUB_URL
