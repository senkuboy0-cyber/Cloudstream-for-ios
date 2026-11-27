package com.lagradost.cloudstream3

import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.SubtitleFile

/**
 * The abstract base class every provider (extension) implements.
 * Ported from the CloudStream Android app MainAPI.kt — the signature is kept
 * compatible so existing extension source code can be compiled into the
 * iOS app (dynamic DEX loading is not possible on iOS, see docs/EXTENSIONS.md).
 */
abstract class MainAPI {
    companion object {
        var overrideData: HashMap<String, ProvidersInfoJson>? = null
        var settingsForProvider: SettingsJson = SettingsJson()
    }

    fun init() {}

    fun overrideWithNewData(data: ProvidersInfoJson) {
        if (this.canBeOverridden) {
            mainUrl = data.url
            this.name = data.name
            data.credentials?.let {
                this.storedCredentials = it
            }
        }
    }

    open var name = "NONE"
    open var mainUrl = "NONE"
    open var storedCredentials: String? = null
    open var canBeOverridden = true

    open var sequentialMainPage = false
    open var sequentialMainPageDelay = 0L
    open var sequentialMainPageScrollDelay = 0L
    var lastHomepageRequest = 0L

    open var lang = "en"

    open val instantLinkLoading = false
    open val hasChromecastSupport = true
    open val hasDownloadSupport = true
    open val usesWebView = false

    var sourcePlugin: String? = null

    open val hasMainPage = false
    open val hasQuickSearch = false

    open val loadLinksTimeoutMs: Long? = null

    open val supportedSyncNames = setOf<SyncIdName>()

    open val supportedTypes = setOf(TvType.Movie, TvType.TvSeries, TvType.Cartoon, TvType.Anime, TvType.OVA)

    open val vpnStatus = VPNStatus.None
    open val providerType = ProviderType.DirectProvider

    open val mainPage = listOf(MainPageData("", "", false))

    open suspend fun getMainPage(page: Int, request: MainPageRequest): HomePageResponse? {
        return null
    }

    open suspend fun search(query: String, page: Int): SearchResponseList? {
        return null
    }

    open suspend fun search(query: String): List<SearchResponse>? {
        return search(query, 1)?.items
    }

    open suspend fun quickSearch(query: String): List<SearchResponse>? {
        return search(query)
    }

    open suspend fun load(url: String): LoadResponse? {
        return null
    }

    open suspend fun extractorVerifierJob(extractorData: String?) {}

    open suspend fun loadLinks(
        data: String,
        isCasting: Boolean = false,
        subtitleCallback: (SubtitleFile) -> Unit,
        callback: (ExtractorLink) -> Unit,
    ): Boolean {
        return false
    }

    /**
     * Converts a (possibly relative) URL to an absolute URL against [mainUrl].
     */
    fun fixUrl(url: String): String {
        if (url.startsWith("http") || url.isEmpty()) {
            return url
        }
        if (mainUrl.isEmpty()) {
            return url
        }

        val mainUrl = mainUrl.trimEnd('/')
        return if (url.startsWith('/')) "$mainUrl$url" else "$mainUrl/$url"
    }

    fun fixUrlNull(url: String?): String? = url?.let { fixUrl(it) }

    fun updateUrl(url: String) {
        mainUrl = url
    }
}

/**
 * Global provider registry. Providers built into the app register here on
 * startup (see providers/ for the built-in implementations).
 */
object APIHolder {
    // Registration happens at startup before coroutines fan out, so plain
    // mutable state is safe under the Kotlin/Native new memory model.
    private val _allProviders = mutableListOf<MainAPI>()

    val allProviders: List<MainAPI>
        get() = _allProviders.toList()

    val unixTime: Long
        get() = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis() / 1000

    val unixTimeMS: Long
        get() = com.lagradost.cloudstream3.utils.TimeUtils.currentTimeMillis()

    fun addProvider(api: MainAPI) {
        if (_allProviders.none { it.name == api.name }) {
            _allProviders.add(api)
        }
    }

    suspend fun removeProvider(api: MainAPI) {
        _allProviders.remove(api)
    }

    fun getApiFromNameNull(apiName: String?): MainAPI? {
        return allProviders.firstOrNull { it.name == apiName }
    }

    fun getApiFromUrlNull(url: String?): MainAPI? {
        if (url == null) return null
        for (api in allProviders) {
            if (url.startsWith(api.mainUrl)) return api
        }
        return null
    }

    fun initAll() {
        allProviders.forEach { api ->
            try {
                api.init()
            } catch (t: Throwable) {
                com.lagradost.cloudstream3.utils.logError(t)
            }
        }
    }
}
