# Architecture

CloudStream for iOS is a faithful port of the Android app architecture. All
platform-independent logic lives in Kotlin (`shared`), the UI lives in
SwiftUI (`iosApp`), and the two meet through the Kotlin/Native Objective-C
framework export.

```
┌────────────────────────────────────────────────────────────────┐
│ iOS app (SwiftUI)                                              │
│  RootView (5 tabs) • HomeView • SearchView • ResultView        │
│  LibraryView • DownloadsView • SettingsView                    │
│  PlayerView (AVPlayer engine) • WebViewScreen (WKWebView)      │
└──────────────────────────┬─────────────────────────────────────┘
                           │ CloudStreamApi facade (Api.kt)
                           │  - primitive-safe suspend functions
                           │  - LibraryCard / ResumeCard / EpisodeCard DTOs
┌──────────────────────────▼─────────────────────────────────────┐
│ shared (Kotlin Multiplatform, commonMain)                      │
│  api/MainAPI.kt          MainAPI abstract class + APIHolder    │
│  models/                 TvType, SearchResponse, LoadResponse, │
│                          Episode, ExtractorLink, SubtitleFile  │
│  ui/APIRepository.kt     Repository + 20-item load cache       │
│  network/Requests.kt     Ktor client (Darwin engine), NiceHttp- │
│                          style API, Cloudflare/DDoS-Guard retry│
│  network/WebViewResolver expect/actual                         │
│  utils/DataStore.kt      JSON key-value store (NSUserDefaults)  │
│  utils/DataStoreHelper.kt bookmarks/resume/watch state         │
│  settings/AppSettings.kt legacy preference keys                │
│  player/PlayerModels.kt  CSPlayerEvent, SubtitleData, tracks   │
│  providers/TestProvider  built-in demo provider                │
└──────────────────────────┬─────────────────────────────────────┘
                           │ expect / actual
┌──────────────────────────▼─────────────────────────────────────┐
│ shared (iosMain)                                               │
│  UserDefaultsStore        KeyValueStore → NSUserDefaults       │
│  CookieStore.ios          NSHTTPCookieStorage sync             │
│  WebViewResolver.ios      delegates to Swift WKWebView bridge  │
└────────────────────────────────────────────────────────────────┘
```

## Porting map (Android → iOS)

| Android | iOS port | Notes |
|---|---|---|
| `library` module (`MainAPI`, models) | `shared` `api/` + `models/` | The upstream `library` module was removed; its provider API is re-implemented 1:1 in KMP. Signatures match so provider source code can be compiled in unchanged. |
| NiceHttp (`app.get/post`) on OkHttp | `network/Requests.kt` on **Ktor 3.5 Darwin** | NSURLSession gives free cookie handling and HTTP support via ATS exception. |
| `WebViewResolver` (android.webkit.WebView) | `WKWebViewResolverBridge` (WKWebView) | Headless WebView solves Cloudflare/DDoS-Guard; cookies flow into `NSHTTPCookieStorage`, which NSURLSession uses automatically. |
| `CloudflareKiller` / `DdosGuardKiller` (OkHttp interceptors) | challenge detection + retry inside `Requests.request` | Same detection (Server header + status + page markers) and same solve-then-retry flow. |
| SharedPreferences `DataStore` | `KeyValueStore` → **NSUserDefaults** | Values stay JSON strings with the same key names (`result_resume_watching_2`, `video_pos_dur`, ...). |
| `CS3IPlayer` (ExoPlayer) | `PlayerViewModel` + `PlayerLayerView` (**AVPlayer**) | HLS/MP4 via AVPlayer, external SRT/VTT subtitles rendered as an overlay, `AVURLAssetHTTPHeaderFieldsKey` supplies Referer/User-Agent, PiP supported. DASH links are filtered (AVPlayer cannot play DASH). |
| Result/Home/Search fragments (XML) | SwiftUI screens | Same layout, colors and interactions; theme hex values ported from `colors.xml` / `Palette.kt`. |
| `PluginManager` (.cs3 DEX extensions) | compile-time provider registry | Runtime dynamic code loading is impossible on iOS. Providers implement the same `MainAPI` and register in `APIHolder` (see [EXTENSIONS.md](EXTENSIONS.md)). |

## Key design decisions

1. **Primitive-safe facade** — Kotlin/Native exports suspend functions as
   completion handlers and erases generics. `CloudStreamApi` therefore
   exposes only non-generic DTOs (`HomeRowsResult`, `MediaLinksResult`,
   `LoadResultValue`, `EpisodeCard`, ...) and primitive parameters, so the
   Swift bridge stays stable.
2. **All string formatting in Kotlin** — meta lines, quality labels, score
   labels and ids are composed in Kotlin helpers to avoid nullable-enum and
   boxed-number edge cases across the bridge.
3. **Same persistence keys** — library data, watch progress and settings use
   the exact key strings of the Android app, so behaviour and any future
   import/export tooling stay compatible.
4. **Cookie pipeline** — WKWebView (`WKHTTPCookieStore`) →
   `NSHTTPCookieStorage.shared` → NSURLSession/Ktor. No manual Cookie header
   plumbing is needed after a challenge is solved.
5. **Unsigned IPA** — CI archives with `CODE_SIGNING_ALLOWED=NO`; sideloading
   tools (AltStore/Sideloadly/TrollStore) sign on install.

## Framework integration

`iosApp/project.yml` (XcodeGen) references
`shared/build/bin/iosArm64/releaseFramework/Shared.framework` and embeds it
into the app bundle. CI builds the framework first with
`./gradlew :shared:linkReleaseFrameworkIosArm64`, then generates and archives
the Xcode project.

## Extension engine

CloudStream `.cs3` extensions run on iOS in an **embedded OpenJDK Zero VM**
(`iosApp/Library/OpenJDKRuntime.xcframework`). All engine code lives in the
self-contained `iosApp/Library/` folder:

- `iosApp/Library/Cs3Host/Cs3JvmHost.m` — JNI glue: creates the VM
  on 8 MB worker threads, registers the `emit`/`reply` natives and submits
  JSON requests to `dev.akash.cs3engine.jvm.EmbeddedEntry`.
- `iosApp/Library/Cs3Engine.swift` — the protocol client: id
  matching, error mapping and typed calls (`loadPlugin`, `search`, `load`,
  `loadLinks`, `webReply`, ...). Answers may arrive out of order.
- `iosApp/Library/ExtensionModels.swift` — normalizes engine JSON into the
  same UI models the built-in provider feeds (`HomeViewModel.UICard`,
  `UIEpisode`, `UILink`).
- `iosApp/Library/ExtensionStore.swift` — plugin registry,
  repository parsing (`repo.json`), install/uninstall, engine start-up and the
  gateway the view models use. Also owns the extension screen lifecycle:
  `openSettings`/`openPopups` calls, the `ui`/`uiClosed`/`popups` events and
  `uiAction` forwarding (core logic, no SwiftUI).
- `iosApp/Library/ExtensionPageBrowser.swift` — the app's browser for an
  extension's own pages: a WKWebView per engine page rid, driven by the
  `page`/`navigate`/`eval`/`closePage` ops, reporting `started`/`finished`/
  `failed`/`request`/interface calls/dialogs back through `webPage`.
- `iosApp/Library/ExtensionWebHandler.swift` — WKWebView
  answers to the engine's `webRequest` events (`solve`, `fetch`, `resolve`;
  page ops route to the page coordinator).
- `iosApp/Library/engine/` — the engine jars bundled as a
  folder reference; the JVM class path at start-up.
- `iosApp/Library/cs3_engine/` — the complete upstream `cs3_engine` source
  vendored from SkyStream (engine Gradle sources, `m2/` CloudStream library
  artifacts, rebuild scripts and patches, test extension), excluded from the
  Xcode target; see `iosApp/Library/README.md`.

The engine conversion and protocol are ported from SkyStream's
`cs3_engine`; see [EXTENSIONS.md](EXTENSIONS.md) for the full flow.
