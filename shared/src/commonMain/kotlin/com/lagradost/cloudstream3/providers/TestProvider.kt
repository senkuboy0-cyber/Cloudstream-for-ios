package com.lagradost.cloudstream3.providers

import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.HomePageList
import com.lagradost.cloudstream3.HomePageResponse
import com.lagradost.cloudstream3.LoadResponse
import com.lagradost.cloudstream3.MainAPI
import com.lagradost.cloudstream3.MainPageData
import com.lagradost.cloudstream3.MainPageRequest
import com.lagradost.cloudstream3.MovieLoadResponse
import com.lagradost.cloudstream3.MovieSearchResponse
import com.lagradost.cloudstream3.Score
import com.lagradost.cloudstream3.SearchResponse
import com.lagradost.cloudstream3.SearchResponseList
import com.lagradost.cloudstream3.utils.SubtitleFile
import com.lagradost.cloudstream3.TvSeriesLoadResponse
import com.lagradost.cloudstream3.TvSeriesSearchResponse
import com.lagradost.cloudstream3.TvType
import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.ExtractorLinkType
import com.lagradost.cloudstream3.utils.Qualities
import com.lagradost.cloudstream3.utils.base64Encode
import com.lagradost.cloudstream3.utils.newExtractorLink

/**
 * Built-in demo provider — port of the CloudStream TestProvider.
 *
 * It ships with the app so home, search, result and playback are fully
 * functional on a fresh install (no extensions needed). All streams are
 * public domain test videos, and it doubles as a reference implementation
 * for developers porting their own providers.
 */
class TestProvider : MainAPI() {
    override var name = "TestProvider"
    override var mainUrl = "https://cloudstream-ios.test"
    override var lang = "en"
    override val hasMainPage = true
    override val hasQuickSearch = true
    override val hasDownloadSupport = true
    override val supportedTypes = setOf(TvType.Movie, TvType.TvSeries)

    override val mainPage = listOf(
        MainPageData("TestProvider", "home", false),
    )

    // Public domain / freely available test streams.
    private val sampleVideos = listOf(
        SampleMedia(
            title = "Big Buck Bunny",
            synopsis = "A large rabbit takes revenge on three bullying rodents in this open movie by Blender Foundation.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/BigBuckBunny.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4",
            year = 2008,
        ),
        SampleMedia(
            title = "Elephants Dream",
            synopsis = "Two strange characters explore a capricious and seemingly infinite machine.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ElephantsDream.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4",
            year = 2006,
        ),
        SampleMedia(
            title = "For Bigger Blazes",
            synopsis = "Introducing Chromecast. For bigger blazes.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerBlazes.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4",
            year = 2015,
        ),
        SampleMedia(
            title = "For Bigger Escapes",
            synopsis = "Introducing Chromecast. For bigger escapes.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerEscapes.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4",
            year = 2015,
        ),
        SampleMedia(
            title = "For Bigger Fun",
            synopsis = "Introducing Chromecast. For bigger fun.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerFun.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4",
            year = 2015,
        ),
        SampleMedia(
            title = "Sintel",
            synopsis = "A girl's quest to find her dragon friend, another open movie by Blender Foundation.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/Sintel.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4",
            year = 2010,
        ),
        SampleMedia(
            title = "Tears of Steel",
            synopsis = "Sci-fi short film by Blender Foundation.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/TearsOfSteel.jpg",
            url = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4",
            year = 2012,
        ),
    )

    // Public HLS test stream (multi-quality).
    private val hlsStream = "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8"

    private data class SampleMedia(
        val title: String,
        val synopsis: String,
        val poster: String,
        val url: String,
        val year: Int,
    )

    private val demoSeries = listOf(
        DemoSeries(
            title = "The Sample Series",
            synopsis = "A demonstration series with two seasons of public domain sample episodes.",
            poster = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerJoyrides.jpg",
            seasons = 2,
            episodesPerSeason = 4,
        ),
    )

    private data class DemoSeries(
        val title: String,
        val synopsis: String,
        val poster: String,
        val seasons: Int,
        val episodesPerSeason: Int,
    )

    private fun movieUrl(media: SampleMedia): String = "$mainUrl/movie/${media.title.replace(' ', '_')}"

    private fun seriesUrl(series: DemoSeries): String = "$mainUrl/series/${series.title.replace(' ', '_')}"

    private fun movieFromUrl(url: String): SampleMedia? {
        val slug = url.substringAfter("/movie/", "")
        return sampleVideos.firstOrNull { it.title.replace(' ', '_') == slug }
    }

    private fun seriesFromUrl(url: String): DemoSeries? {
        val slug = url.substringAfter("/series/", "")
        return demoSeries.firstOrNull { it.title.replace(' ', '_') == slug }
    }

    private fun movieCard(media: SampleMedia): MovieSearchResponse = MovieSearchResponse(
        name = media.title,
        url = movieUrl(media),
        apiName = this.name,
        type = TvType.Movie,
        posterUrl = media.poster,
        year = media.year,
        score = Score.from100(70 + (media.title.length * 3) % 30),
    )

    private fun seriesCard(series: DemoSeries): TvSeriesSearchResponse = TvSeriesSearchResponse(
        name = series.title,
        url = seriesUrl(series),
        apiName = this.name,
        type = TvType.TvSeries,
        posterUrl = series.poster,
        year = 2020,
        episodes = series.seasons * series.episodesPerSeason,
    )

    override suspend fun getMainPage(page: Int, request: MainPageRequest): HomePageResponse {
        return HomePageResponse(
            items = listOf(
                HomePageList(
                    name = "Sample Movies",
                    list = sampleVideos.map { movieCard(it) },
                ),
                HomePageList(
                    name = "Sample Series",
                    list = demoSeries.map { seriesCard(it) },
                ),
            ),
        )
    }

    override suspend fun search(query: String, page: Int): SearchResponseList {
        val q = query.trim().lowercase()
        val movies = sampleVideos.filter { it.title.lowercase().contains(q) || q.isEmpty() }
            .take(10)
            .map { movieCard(it) }
        val series = demoSeries.filter { it.title.lowercase().contains(q) || q.isEmpty() }
            .map { seriesCard(it) }
        return SearchResponseList(movies + series)
    }

    override suspend fun quickSearch(query: String): List<SearchResponse> {
        return search(query, 1).items.take(6)
    }

    override suspend fun load(url: String): LoadResponse {
        val media = movieFromUrl(url)
        if (media != null) {
            return MovieLoadResponse(
                name = media.title,
                url = url,
                apiName = this.name,
                type = TvType.Movie,
                dataUrl = media.url,
                posterUrl = media.poster,
                year = media.year,
                plot = media.synopsis,
                score = Score.from10(8.2),
                tags = listOf("Animation", "Demo", "Public Domain"),
                duration = 10,
                contentRating = "PG",
            )
        }

        val series = seriesFromUrl(url)
        if (series != null) {
            val episodes = mutableListOf<Episode>()
            for (season in 1..series.seasons) {
                for (ep in 1..series.episodesPerSeason) {
                    val mediaForEpisode = sampleVideos[(season * ep + ep) % sampleVideos.size]
                    episodes.add(
                        Episode(
                            data = mediaForEpisode.url,
                            name = "S$season E$ep - ${mediaForEpisode.title}",
                            season = season,
                            episode = ep,
                            posterUrl = mediaForEpisode.poster,
                            description = mediaForEpisode.synopsis,
                            score = Score.from10(7.5 + ((ep + season) % 3) * 0.5),
                        ),
                    )
                }
            }
            return TvSeriesLoadResponse(
                name = series.title,
                url = url,
                apiName = this.name,
                type = TvType.TvSeries,
                episodes = episodes,
                posterUrl = series.poster,
                year = 2020,
                plot = series.synopsis,
                score = Score.from10(8.0),
                tags = listOf("Demo", "Drama"),
                showStatus = com.lagradost.cloudstream3.ShowStatus.Completed,
            )
        }

        throw IllegalStateException("Unknown url $url for provider $name")
    }

    override suspend fun loadLinks(
        data: String,
        isCasting: Boolean,
        subtitleCallback: (SubtitleFile) -> Unit,
        callback: (ExtractorLink) -> Unit,
    ): Boolean {
        // An embedded demo subtitle (WebVTT) as a data URI so playback has
        // working subtitles without any network dependency.
        val vtt = """
            WEBVTT

            1
            00:00:00.000 --> 00:00:04.000
            CloudStream for iOS - TestProvider demo stream

            2
            00:00:04.000 --> 00:00:08.000
            This subtitle is embedded in the provider (data URI)

            3
            00:00:08.000 --> 00:00:12.000
            Subtitle rendering works with AVPlayer

            4
            00:00:12.000 --> 00:00:20.000
            Enjoy the show!
        """.trimIndent()
        val dataUri = "data:text/vtt;base64," + base64Encode(vtt)
        subtitleCallback(SubtitleFile(lang = "English", url = dataUri))

        if (data.startsWith("http") && data.contains(".m3u8")) {
            callback(
                newExtractorLink(
                    source = this.name,
                    name = this.name,
                    url = data,
                    type = ExtractorLinkType.M3U8,
                ) {
                    this.quality = Qualities.Unknown.value
                    this.referer = this@TestProvider.mainUrl
                },
            )
            return true
        }

        // Offer the same stream through HLS (adaptive) and MP4 (direct).
        callback(
            newExtractorLink(
                source = this.name,
                name = this.name,
                url = data,
                type = ExtractorLinkType.VIDEO,
            ) {
                this.quality = Qualities.P1080.value
                this.referer = this@TestProvider.mainUrl
            },
        )

        callback(
            newExtractorLink(
                source = this.name,
                name = "${this.name} (HLS)",
                url = hlsStream,
                type = ExtractorLinkType.M3U8,
            ) {
                this.quality = Qualities.Unknown.value
                this.referer = this@TestProvider.mainUrl
            },
        )

        return true
    }
}
