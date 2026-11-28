# Extensions on iOS

CloudStream extensions (`.cs3` files) are Android DEX libraries. They **do
run** on iOS in this app — inside an embedded JVM.

## How it works

The app embeds **OpenJDK Zero** (an interpreter-only JVM, no JIT) as
`OpenJDKRuntime.xcframework`. When an extension is used:

1. The `.cs3` file (a DEX archive) is converted to JVM class files by the
   engine (dex2jar, in-process, cached per plugin in the app's Application
   Support directory).
2. The extension runs against CloudStream's library (`library-jvm-1.0.1.jar`,
   patched for iOS) plus stand-ins for the Android classes extensions call
   (`android-stubs.jar`, `app-shims.jar`).
3. The app talks to the engine over a JSON protocol
   (`hello`, `loadPlugin`, `providers`, `mainPage`, `search`, `load`,
   `loadLinks`, `setRepositories`, `webReply`, …). Requests are answered
   asynchronously and may complete out of order; answers are matched by id.

The engine and this integration are ported from
[SkyStream](https://github.com/akashdh11/skystream)'s `cs3_engine` package,
whose iOS approach (embedded OpenJDK Zero VM + DEX-to-JVM conversion) this app
adopts. JNI glue lives in `iosApp/Library/Cs3Host/Cs3JvmHost.m`;
the Swift protocol client is `iosApp/Library/Cs3Engine.swift`. All engine code
(Swift client, JNI host, engine jars, embedded JVM) is grouped in
`iosApp/Library/`, together with the complete upstream `cs3_engine` source
vendored from SkyStream (`iosApp/Library/cs3_engine/`, reference only —
excluded from the Xcode target). The extension store the UI talks to is
`iosApp/Library/ExtensionStore.swift` (core logic; views only observe its
published state).

```
SwiftUI app ──▶ Cs3Engine (Swift, JSON protocol)
                   │ JNI (Cs3JvmHost.m)
                   ▼
        Embedded OpenJDK Zero VM
                   │ class path = <bundle>/engine/*.jar
                   ▼
        Extension DEX ──▶ JVM classes ──▶ providers
```

## What the app does with extensions

- **Installing**: Settings → Extensions → + lets you add a CloudStream
  repository (a `repo.json` URL) or install a single `.cs3` URL directly.
  Plugins an extension adds on load (`repositoryAdded`) are kept as well.
- **Home / Search**: every provider of every loaded extension answers through
  the engine, and its results are merged into the same rows and grids as the
  built-in provider.
- **Result screen**: titles from an extension provider load through
  `load`; episodes and the movie data string come from the extension.
- **Playback**: `loadLinks` returns links and subtitles, played by AVPlayer
  (HLS `M3U8` and progressive `FILE`; DASH is filtered like elsewhere).
- **Bot checks**: when an extension's request meets a Cloudflare-style check,
  the engine asks the app (`webRequest`, op `solve`) and the app answers from
  a hidden **WKWebView** — cookies and user agent are handed back so the
  extension's own requests carry the clearance. The same WKWebView flow
  answers `fetch` (request sent from a page on the site) and `resolve`
  (CloudStream's WebViewResolver: requests the page makes are reported with
  `webCaptured`, the extension's script runs with `webScript`).

## Engine data directories

| Path (Application Support) | What |
|---|---|
| `cloudstream-engine/` | the JVM's working directory (`user.home`), converted plugin code and plugin settings |
| `cloudstream/plugins/` | downloaded `.cs3` files |
| `cloudstream/installed-extensions.json` | the installed plugin registry |
| `cloudstream/repositories.json` | the repository list |

## Limitations

- Extension screens (a plugin's own settings dialog) are not drawn yet; the
  app closes pop-up windows automatically so calls complete. A full renderer
  for the engine's `ui` event trees is planned.
- The JVM is capped at 512 MB heap (`-Xmx512m`) with the serial collector —
  the same settings SkyStream ships on iOS.

## Porting a provider into the app instead

The shared Kotlin module still carries the full `MainAPI` API
(`shared/src/commonMain/kotlin/com/lagradost/cloudstream3/`): a provider
compiled into the app behaves exactly like on Android and needs no engine.
Both paths coexist — built-in providers and extension providers answer
side by side.
