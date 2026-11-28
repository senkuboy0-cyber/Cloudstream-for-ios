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

## Extension screens (settings, dialogs, pages)

Extensions can build their own UI in Kotlin — a settings dialog written with
Android views (`LinearLayout`, `TextView`, `Switch`, …) opened through the
plugin's `openSettings`. The app supports this end to end:

- A plugin whose class sets `openSettings` reports `hasSettings` when loaded;
  the extensions screen shows a **gear icon** next to it, and a life-preserver
  icon when the extension left windows in the background (its Support
  button, the engine's `popups`/`openPopups`).
- Opening it calls `openSettings`; the engine runs the plugin's code in the
  VM and publishes the window it builds as a tree through the `ui` event
  (only text, controls and structure — like SkyStream's sheet).
- `ExtensionScreenView` renders that tree with native SwiftUI controls
  (rows/columns, text, buttons, fields, switches, dropdowns, sliders,
  progress), and every tap, toggle, edit, select or slide goes back as a
  `uiAction` (`click`, `check`, `text`, `submit`, `select`, `slide`), so the
  extension's listeners run exactly as they do on Android.
- A window that contains a WebView (an extension's own page, e.g. a
  Cloudflare bypass dialog) opens as a real **WKWebView** through the page
  protocol (`ExtensionPageCoordinator`): `page`/`navigate`/`eval`/`closePage`
  ops drive the browser, its events go back as `webPage` (`started`,
  `finished`, `failed`, `request`, `message`, `call`, `dialog`), its cookies
  are mirrored into the engine's cookie jar, and the extension's JavaScript
  interfaces are injected into the page.

## Engine data directories

| Path (Application Support) | What |
|---|---|
| `cloudstream-engine/` | the JVM's working directory (`user.home`), converted plugin code and plugin settings |
| `cloudstream/plugins/` | downloaded `.cs3` files |
| `cloudstream/installed-extensions.json` | the installed plugin registry |
| `cloudstream/repositories.json` | the repository list |

## Limitations

- An extension screen's tree carries no sizes or colours (the engine's
  protocol), so the sheet renders the extension's structure with the app's
  own look; code-drawn icons show as placeholders.
- The JVM is capped at 512 MB heap (`-Xmx512m`) with the serial collector —
  the same settings SkyStream ships on iOS.

## Porting a provider into the app instead

The shared Kotlin module still carries the full `MainAPI` API
(`shared/src/commonMain/kotlin/com/lagradost/cloudstream3/`): a provider
compiled into the app behaves exactly like on Android and needs no engine.
Both paths coexist — built-in providers and extension providers answer
side by side.
