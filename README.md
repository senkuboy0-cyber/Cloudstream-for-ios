# CloudStream for iOS

**Kotlin Multiplatform port of [CloudStream](https://github.com/recloudstream/cloudstream) for iPhone and iPad.**

CloudStream is a media browser: it discovers content through pluggable *providers* and plays it with a built-in player. This repository ports the Android app — its provider API, data layer, settings and UI/UX — to iOS using **Kotlin Multiplatform** for all shared logic and **SwiftUI** for the interface. The Android-only `library` module of the upstream repository has been removed; everything it provided is re-implemented here as platform-neutral Kotlin.

[![Build IPA](https://github.com/senkuboy0-cyber/Cloudstream-for-ios/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/senkuboy0-cyber/Cloudstream-for-ios/actions/workflows/build-ipa.yml)
[![Release](https://img.shields.io/badge/download-latest%20IPA-blue)](https://github.com/senkuboy0-cyber/Cloudstream-for-ios/releases/latest)

## Features

- **Same UI/UX as the Android app** — bottom navigation (Home, Search, Library, Downloads, Settings), the exact CloudStream dark theme palette (Dark / Black / Amoled / Light / Dracula / Lavender / Silent Blue), the full primary color palette, poster cards, rows, episode lists and player controls.
- **Kotlin Multiplatform core** — models (`MainAPI`, `SearchResponse`, `LoadResponse`, `ExtractorLink`, ...), the HTTP layer (Ktor + Darwin/NSURLSession), cookies, DataStore and settings are shared Kotlin in the `shared` module.
- **AVPlayer (AVFoundation) player engine** — the iOS replacement for ExoPlayer: HLS and MP4 playback, resume positions, playback speed, source/mirror switching, external subtitles (SRT / VTT / data-URIs), skip-intro, auto-play next episode and Picture-in-Picture.
- **WKWebView integration** — Cloudflare and DDoS-Guard challenges are solved automatically with a headless WKWebView (the equivalent of the Android `WebViewResolver` + `CookieManager` flow), cookies are shared into `NSHTTPCookieStorage` so all subsequent requests carry them. A visible in-app browser screen is included as well.
- **Built-in provider system** — the `TestProvider` demo provider ships compiled into the app so home, search, result and playback work out of the box (public-domain sample streams).
- **Real CloudStream extensions (.cs3) run on iOS** — an embedded OpenJDK Zero VM (interpreter-only, no JIT) converts extension DEX code to JVM classes in-process and runs it, the same approach SkyStream proven on iOS. Install extensions from any CloudStream repository (`repo.json`) or a direct `.cs3` URL in Settings → Extensions; their providers join home, search, result and playback, and Cloudflare-style bot checks are cleared through a hidden WKWebView. See [docs/EXTENSIONS.md](docs/EXTENSIONS.md).
- **Library data** — bookmarks, subscriptions, favorites, continue-watching and per-episode watch states, persisted in `NSUserDefaults` through the same JSON/DataStore key scheme as the Android app.
- **Automatic IPA releases** — every push to `main` builds a release IPA on the latest Xcode via GitHub Actions and publishes it to [Releases](https://github.com/senkuboy0-cyber/Cloudstream-for-ios/releases).

## Installing the IPA

The released IPA is **unsigned**. Install it with any of the standard sideloading tools:

| Tool | Notes |
|------|-------|
| [AltStore](https://altstore.io/) | Free with an Apple ID (7-day resign), recommended |
| [Sideloadly](https://sideloadly.io/) | Free Apple ID signing on Windows/macOS |
| [TrollStore](https://github.com/opa334/TrollStore) | Permanently signed on supported firmware |
| Xcode | `Window > Devices` → drag the IPA or build from source |

No paid developer account is required.

## Building from source

Requires macOS with the latest Xcode, JDK 17 and (optionally) [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
# 1. Build the Kotlin framework for iOS devices
./gradlew :shared:linkReleaseFrameworkIosArm64

# 2. Generate and open the Xcode project
cd iosApp
xcodegen generate
open CloudStream.xcodeproj
```

Or simply let CI do it — the [Build IPA workflow](.github/workflows/build-ipa.yml) produces a release IPA on every push to `main` and attaches it to GitHub Releases. See [docs/BUILDING.md](docs/BUILDING.md) for details.

## Project layout

```
├── shared/                  # Kotlin Multiplatform core (iOS targets)
│   └── src/
│       ├── commonMain/      # Models, MainAPI, network (Ktor), DataStore,
│       │                    # settings, APIRepository, player models
│       └── iosMain/         # NSUserDefaults store, NSHTTPCookieStorage,
│                            # WKWebView resolver bridge
├── iosApp/
│   ├── project.yml          # XcodeGen project definition
│   ├── Library/             # ALL cs3 extension engine code in one place:
│   │                        # Cs3Engine/ExtensionWebHandler/ExtensionModels
│   │                        # (Swift), Cs3Host (JNI host), engine/ (CS3
│   │                        # engine jars), OpenJDKRuntime.xcframework (JVM)
│   │                        # and the vendored cs3_engine/ upstream source
│   └── CloudStream/         # SwiftUI app — UI only (Views, Player, Bridge,
│                            # Extensions store)
├── docs/                    # BUILDING, ARCHITECTURE, EXTENSIONS
└── .github/workflows/       # IPA build + release pipeline
```

## Documentation

- [docs/BUILDING.md](docs/BUILDING.md) — local development and the CI pipeline
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — how the port is structured
- [docs/EXTENSIONS.md](docs/EXTENSIONS.md) — how providers work on iOS and how to port one

## Status & roadmap

Implemented: home, search, result pages, AVPlayer playback, library/bookmarks, continue watching, settings with full theme system, Cloudflare bypass via WKWebView, downloads to the Files app, update checker, CloudStream .cs3 extension loading through the embedded JVM engine.

Planned: full rendering of extension settings screens (extension `ui` trees), AniList / MAL sync, OpenSubtitles integration, chromecast-equivalent streaming, torrent sources (not possible on iOS).

## Disclaimer

CloudStream does **not** host or provide any content. It is a media browser; all content comes from providers that users install themselves. The built-in demo provider only streams public-domain sample videos. The developers of this port are not responsible for any content accessed through third-party providers.

## License

[Apache License 2.0](LICENSE) — same as the upstream CloudStream project.
