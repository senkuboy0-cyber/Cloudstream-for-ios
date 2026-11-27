package com.lagradost.cloudstream3.ui

import com.lagradost.cloudstream3.APIHolder
import com.lagradost.cloudstream3.DubStatus
import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.HomePageList
import com.lagradost.cloudstream3.HomePageResponse
import com.lagradost.cloudstream3.LoadResponse
import com.lagradost.cloudstream3.MainAPI
import com.lagradost.cloudstream3.MainPageRequest
import com.lagradost.cloudstream3.ProviderType
import com.lagradost.cloudstream3.SearchResponse
import com.lagradost.cloudstream3.SearchResponseList
import com.lagradost.cloudstream3.utils.SubtitleFile
import com.lagradost.cloudstream3.TvType
import com.lagradost.cloudstream3.VPNStatus
import com.lagradost.cloudstream3.mvvm.Resource
import com.lagradost.cloudstream3.mvvm.safeApiCall
import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.TimeUtils
import com.lagradost.cloudstream3.utils.logError
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Repository wrapper around providers — port of the Android app
 * ui/APIRepository.kt including the rolling 20-item load cache.
 */
class APIRepository(private val api: MainAPI) {
    companion object {
        const val DEFAULT_TIMEOUT = 120_000L
        const val MAX_TIMEOUT = DEFAULT_TIMEOUT * 4
        const val MIN_TIMEOUT = 5_000L

        val dubStatusActive = mutableSetOf(DubStatus.Subbed, DubStatus.Dubbed)

        val noneApi = object : MainAPI() {
            override var name = "None"
            override var mainUrl = "NONE"
            override val hasMainPage = false
            override val supportedTypes = setOf<TvType>()
        }

        val randomApi = object : MainAPI() {
            override var name = "Random"
            override var mainUrl = "NONE"
            override val hasMainPage = false
            override val supportedTypes = setOf<TvType>()
        }

        class SavedLoadResponse(
            val unixTime: Long,
            val response: Resource<LoadResponse>,
            val hash: Pair<String, String>,
        )

        private val cache = mutableListOf<SavedLoadResponse>()
        private val cacheMutex = Mutex()

        fun getTimeout(desired: Long?): Long {
            if (desired == null) return DEFAULT_TIMEOUT
            return desired.coerceIn(MIN_TIMEOUT, MAX_TIMEOUT)
        }

        private fun isInvalidData(data: LoadResponse?): Boolean {
            if (data == null) return true
            if (data.recommendations?.isEmpty() == false) return false
            if (data.type == TvType.Torrent) return false
            if (data.type.isEpisodeBased() && data is com.lagradost.cloudstream3.EpisodeResponse) {
                return false
            }
            return data.plot == null && data.year == null && data.score == null && data.actors == null &&
                data.tags.isNullOrEmpty() && data.duration == null && data.trailers.isEmpty()
        }
    }

    val hasMainPage: Boolean get() = api.hasMainPage
    val providerType: ProviderType get() = api.providerType
    val name: String get() = api.name
    val mainUrl: String get() = api.mainUrl
    val mainPage: List<com.lagradost.cloudstream3.MainPageData> get() = api.mainPage
    val hasQuickSearch: Boolean get() = api.hasQuickSearch
    val vpnStatus: VPNStatus get() = api.vpnStatus

    suspend fun load(url: String): Resource<LoadResponse> {
        // Cache check (10 minute TTL, 20 item rolling cache) — same as Android.
        cacheMutex.withLock {
            val saved = cache.firstOrNull { it.hash == Pair(api.name, url) }
            if (saved != null && TimeUtils.currentTimeMillis() - saved.unixTime < 10 * 60 * 1000) {
                return saved.response
            }
        }

        val response = safeApiCall {
            val parsed = api.load(url)
            if (parsed == null || isInvalidData(parsed)) {
                throw IllegalStateException("Invalid response from provider ${api.name}")
            }
            parsed
        }

        cacheMutex.withLock {
            cache.add(SavedLoadResponse(TimeUtils.currentTimeMillis(), response, Pair(api.name, url)))
            while (cache.size > 20) {
                cache.removeAt(0)
            }
        }

        return response
    }

    suspend fun search(query: String, page: Int): Resource<SearchResponseList> {
        return safeApiCall {
            val parsed = api.search(query, page)
            parsed ?: SearchResponseList(emptyList())
        }
    }

    suspend fun quickSearch(query: String): Resource<SearchResponseList> {
        return safeApiCall {
            val parsed = api.quickSearch(query)
            SearchResponseList(parsed ?: emptyList())
        }
    }

    suspend fun waitForHomeDelay() {
        if (api.sequentialMainPage) {
            val time = TimeUtils.currentTimeMillis() - api.lastHomepageRequest
            if (time < api.sequentialMainPageDelay) {
                val delayMs = api.sequentialMainPageDelay - time
                kotlinx.coroutines.delay(delayMs)
            }
        }
        api.lastHomepageRequest = TimeUtils.currentTimeMillis()
    }

    /** Loads the main page. [nameIndex] selects one of the provider mainPage tabs. */
    suspend fun getMainPage(
        page: Int,
        nameIndex: Int? = null,
    ): Resource<List<HomePageResponse?>> {
        return safeApiCall {
            val requests = if (nameIndex == null) {
                api.mainPage.map { MainPageRequest(it.name, it.data, it.horizontalImages) }
            } else {
                api.mainPage.getOrNull(nameIndex)?.let {
                    listOf(MainPageRequest(it.name, it.data, it.horizontalImages))
                } ?: emptyList()
            }

            if (requests.isEmpty()) {
                return@safeApiCall listOf<HomePageResponse?>(null)
            }

            if (api.sequentialMainPage) {
                val list = mutableListOf<HomePageResponse?>()
                requests.forEach { request ->
                    waitForHomeDelay()
                    list.add(api.getMainPage(page, request))
                }
                list
            } else {
                coroutineScope {
                    requests.map { request ->
                        async { api.getMainPage(page, request) }
                    }.awaitAll()
                }
            }
        }
    }

    suspend fun extractorVerifierJob(extractorData: String?) {
        try {
            api.extractorVerifierJob(extractorData)
        } catch (t: Throwable) {
            logError(t)
        }
    }

    suspend fun loadLinks(
        data: String,
        isCasting: Boolean,
        subtitleCallback: (SubtitleFile) -> Unit,
        callback: (ExtractorLink) -> Unit,
    ): Boolean {
        return try {
            val result = api.loadLinks(
                data = data,
                isCasting = isCasting,
                subtitleCallback = subtitleCallback,
                callback = callback,
            )
            // Also try built-in extractors on any URLs embedded in data.
            if (!result && data.startsWith("http")) {
                com.lagradost.cloudstream3.utils.ExtractorApi.loadExtractor(
                    data,
                    api.mainUrl,
                    subtitleCallback,
                    callback,
                )
            } else {
                result
            }
        } catch (t: Throwable) {
            logError(t)
            false
        }
    }
}

/**
 * Searches across all enabled providers (like the Android search flow).
 */
suspend fun searchAllProviders(
    query: String,
    enabledCheck: (String) -> Boolean = { true },
): List<SearchResponse> = coroutineScope {
    val repos = APIHolder.allProviders
        .filter { enabledCheck(it.name) && it.supportedTypes.isNotEmpty() }
        .map { APIRepository(it) }

    repos.map { repo ->
        async {
            try {
                repo.search(query, 1)
            } catch (t: Throwable) {
                logError(t)
                null
            }
        }
    }.awaitAll()
        .mapNotNull { it?.valueOrNull() }
        .flatMap { it.items }
}

/**
 * Loads the home page of all enabled providers, aggregated into rows
 * (each row is tagged with its provider name like on Android).
 */
suspend fun loadAllHomePages(
    page: Int = 1,
    enabledCheck: (String) -> Boolean = { true },
): List<HomePageList> = coroutineScope {
    val repos = APIHolder.allProviders
        .filter { enabledCheck(it.name) && it.hasMainPage }
        .map { APIRepository(it) }

    repos.map { repo ->
        async {
            try {
                repo.getMainPage(page)
            } catch (t: Throwable) {
                logError(t)
                null
            }
        }
    }.awaitAll()
        .mapNotNull { it?.valueOrNull() }
        .flatMap { responses ->
            responses.filterNotNull().flatMap { response ->
                response.items.map { list ->
                    HomePageList(
                        name = list.name,
                        list = list.list,
                        isHorizontalImages = list.isHorizontalImages,
                        apiName = list.list.firstOrNull()?.apiName,
                    )
                }
            }
        }
}

/** Small helper to safely read a Resource success value. */
fun <T> Resource<T>.valueOrNull(): T? = (this as? Resource.Success)?.value
