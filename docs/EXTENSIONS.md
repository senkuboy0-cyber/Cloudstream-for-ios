# Providers & Extensions on iOS

## Why `.cs3` extensions cannot run on iOS

CloudStream extensions (`.cs3` files) are Android DEX libraries loaded at
runtime through `dal.system.PathClassLoader`. iOS does not allow loading or
JIT-compiling arbitrary code at runtime (App Store policy and code-signing
enforcement), so DEX-based extension loading is **impossible** on iOS.

This port keeps the extension *API* intact and changes only the *loading
mechanism*: providers are compiled into the app binary with the exact same
`MainAPI` interface. Any CloudStream extension written in Kotlin can be ported
by adding its source to the `shared` module — no logic changes required.

## The provider API

Everything lives in `shared/src/commonMain/kotlin/com/lagradost/cloudstream3/`:

```kotlin
abstract class MainAPI {
    open var name = "NONE"
    open var mainUrl = "NONE"
    open var lang = "en"
    open val hasMainPage = false
    open val supportedTypes = setOf(TvType.Movie, TvType.TvSeries, ...)
    open val mainPage = listOf(MainPageData("", "", false))

    open suspend fun getMainPage(page: Int, request: MainPageRequest): HomePageResponse?
    open suspend fun search(query: String, page: Int): SearchResponseList?
    open suspend fun quickSearch(query: String): List<SearchResponse>?
    open suspend fun load(url: String): LoadResponse?
    open suspend fun loadLinks(
        data: String,
        isCasting: Boolean = false,
        subtitleCallback: (SubtitleFile) -> Unit,
        callback: (ExtractorLink) -> Unit,
    ): Boolean
}
```

The helper builders match the Android extension API exactly:
`newExtractorLink`, `newEpisode`, `newMovieLoadResponse`,
`newTvSeriesLoadResponse`, `newHomePageResponse`, `SearchResponse.addPoster`,
`SearchResponse.addQuality`, `MainAPI.fixUrl` and so on.

## Porting an extension in 4 steps

1. **Copy the provider source** from the Android extension repo into
   `shared/src/commonMain/kotlin/com/lagradost/cloudstream3/providers/`.
   Most files compile as-is: the model signatures, builder functions and
   HTTP layer (`app.get/post`, `Requests`) all exist here. Replace
   `org.jsoup` HTML parsing with `com.fleeksoft.ksoup` (the KMP jsoup port —
   same selectors) and Jackson parsing with `parseJson<T>()` /
   `toJson()` from `utils/JsonUtils.kt`.

2. **Register the provider** in `registerBuiltinProviders()`
   (`Api.kt`):

   ```kotlin
   fun registerBuiltinProviders() {
       APIHolder.addProvider(TestProvider())
       APIHolder.addProvider(MySiteProvider())   // your provider
       APIHolder.initAll()
   }
   ```

3. **WebView-dependent code** — if the provider uses `WebViewResolver` for
   Cloudflare, it works unchanged: the iOS `WebViewResolver` drives a headless
   WKWebView through the `WebViewResolverHandler` protocol implemented in
   `iosApp/CloudStream/Bridge/WebViewResolverBridge.swift`.

4. **Build** — the provider appears automatically on the home page (if
   `hasMainPage`), in search, and in Settings → Providers where users can
   enable/disable it.

## Reference implementation

`providers/TestProvider.kt` is a complete, working provider: main page rows,
search (plain + quick), movies and a two-season series, multiple quality
links (MP4 + HLS), and an embedded WebVTT subtitle delivered as a `data:` URI.
Use it as the template for new providers.

## Distribution notes

- Providers compiled this way ship inside the IPA — there is no store to
  install from at runtime.
- Keep providers in separate Kotlin files per site so they stay easy to
  review.
- `APIRepository` (loading + 20-item cache), `APIHolder` (registry) and the
  Home/Search aggregation behave exactly like the Android app.

## Future options

- **KMP extension framework**: a companion XCFramework per extension is
  theoretically possible but cannot be downloaded at runtime (code-signing),
  so it would still require app updates.
- **JavaScript providers**: a JS engine (e.g. JavaScriptCore) could host a
  future JS provider format — not part of the current API.
