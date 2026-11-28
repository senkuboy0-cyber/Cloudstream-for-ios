# Library

Everything needed to load and run CloudStream `.cs3` extensions on iOS lives
in this folder. The SwiftUI app (`../CloudStream/`) calls into it; no other
part of the app knows how the engine works.

## Contents

| Path | What it is |
|---|---|
| `Cs3Engine.swift` | Swift protocol client for the engine (JSON over JNI, answers matched by id) |
| `ExtensionStore.swift` | Plugin registry and repository management: engine start-up, install/uninstall of `.cs3` files, `repo.json` parsing, provider calls for the rest of the app, and the extension screen lifecycle (`openSettings`, `ui` events, `uiAction`). Core logic (Combine only, no SwiftUI) — views observe its published state |
| `ExtensionModels.swift` | Engine JSON → shared UI models (`UICard`, `UIEpisode`, `UILink`, ...) |
| `ExtensionWebHandler.swift` | Answers the engine's `webRequest` events through WKWebView (`solve`, `fetch`, `resolve`) |
| `ExtensionPageBrowser.swift` | The browser behind an extension's own WebView windows: a WKWebView per page (`page`/`navigate`/`eval`/`closePage` ops), its events, cookies, JavaScript interfaces and dialogs reported back through `webPage` |
| `Cs3Host/` | Objective-C JNI host (`Cs3JvmHost.m`): boots the embedded VM on 8 MB worker threads and bridges requests to `dev.akash.cs3engine.jvm.EmbeddedEntry` |
| `engine/` | The 67 engine jars bundled as a folder reference — the JVM class path at startup (`<bundle>/engine/*.jar`) |
| `OpenJDKRuntime.xcframework` | Embedded OpenJDK Zero VM (interpreter-only, arm64) built from SkyStream's `tool/ios` scripts |
| `cs3_engine/` | The complete upstream cs3_engine source vendored from [SkyStream](https://github.com/akashdh11/skystream) (see below) |

## Runtime flow

```
SwiftUI app ──▶ Cs3Engine.swift (JSON protocol)
                   │ JNI (Cs3Host/Cs3JvmHost.m)
                   ▼
        Embedded OpenJDK Zero VM (OpenJDKRuntime.xcframework)
                   │ class path = engine/*.jar
                   ▼
        Extension DEX ──▶ dex2jar ──▶ JVM classes ──▶ Rhino (extension JS)
```

The SwiftUI app (`../CloudStream/`) calls into `ExtensionStore` for every
extension operation and never touches the engine directly.

## Vendored upstream source (`cs3_engine/`)

Copied verbatim from SkyStream's `packages/cs3_engine` so the engine artifacts
can be inspected and rebuilt without cloning their repo. **This tree is
excluded from the Xcode target** (see `project.yml`) — it is reference/source
material, not app code.

- `engine/` — Gradle sources of `engine-core`, `engine-jvm`, `app-shims`
  (incl. `plugins/`, `syncproviders/`, `host/` hooks), `android-stubs`,
  `framework-gen`, `ui-core`, `test-fixtures`
- `m2/` — prebuilt CloudStream library artifacts the jars resolve against
  (`com.lagradost.api:library[-android|-jvm]:1.0.1`, incl. sources jars)
- `tool/` — rebuild scripts (`build_engine.sh`, `build_cloudstream_library.sh`,
  `build_test_extension.sh`) and the library patches
  (`patches/0001-webviewresolver-host.patch`), plus the iOS OpenJDK build
  scripts and VM patches (`tool/ios/`)
- `test_extension/` — source of the SkyStream test `.cs3` used to verify the
  engine end to end
- `BUILD_INSTRUCTIONS.md` — which script rebuilds which artifact and what it
  needs
- `upstream-ios-classes/` — SkyStream's original Flutter JNI host
  (`Cs3EnginePlugin.{h,m}`), kept as reference; our `Cs3Host/` is the
  Flutter-free port of it

The prebuilt artifacts committed in this repo (`engine/*.jar` and the
xcframework) are byte-identical to SkyStream's `assets/engine/*.jar` and
`ios/Frameworks/OpenJDKRuntime.xcframework` (verified by checksum), so a
rebuild is only needed when `cs3_engine/engine/` or the patches change.
