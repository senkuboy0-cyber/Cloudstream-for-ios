# Building CloudStream for iOS

## Requirements

| Tool | Version | Used for |
|------|---------|----------|
| macOS + Xcode | Latest stable | Swift compilation, archiving, IPA packaging |
| JDK | 17 (Temurin recommended) | Gradle, Kotlin compiler |
| Gradle | 9.4.1 (via wrapper) | Build orchestration |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | latest | Generating the `.xcodeproj` from `project.yml` |

Kotlin 2.4.0 compiles the `shared` module for iOS. Framework **linking** for
Apple targets requires a macOS host (the Apple SDK toolchain is macOS-only);
Kotlin source compilation can be verified on Linux with klibs cross-compilation.

## Local build (macOS)

```bash
git clone https://github.com/senkuboy0-cyber/Cloudstream-for-ios.git
cd Cloudstream-for-ios

# 1. Compile + link the Kotlin Multiplatform framework (iosArm64 = device)
./gradlew :shared:linkReleaseFrameworkIosArm64

# 2. Generate the Xcode project (or run `brew install xcodegen` first)
cd iosApp
xcodegen generate

# 3. Open and run
open CloudStream.xcodeproj
```

In Xcode select the `CloudStream` scheme and a device, then **Product → Run**.
The framework dependency is pre-built at
`shared/build/bin/iosArm64/releaseFramework/Shared.framework` and embedded by
the generated project.

### Simulator builds

```bash
./gradlew :shared:linkDebugFrameworkIosSimulatorArm64
```

Adjust the framework path in `iosApp/project.yml` if you target the simulator,
or generate the project with the matching framework path.

## Unsigned release IPA (no Apple developer account)

```bash
xcodebuild archive \
  -project iosApp/CloudStream.xcodeproj \
  -scheme CloudStream \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/CloudStream.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""

mkdir -p build/Payload
cp -R build/CloudStream.xcarchive/Products/Applications/CloudStream.app build/Payload/
cd build && zip -qry CloudStream.ipa Payload
```

Sign the resulting IPA with AltStore, Sideloadly or TrollStore, or re-sign it
with your own certificate:

```bash
codesign --force --sign "Apple Development: you@example.com" --deep CloudStream.app
```

## CI (GitHub Actions)

`.github/workflows/build-ipa.yml` runs on every push to `main` and on manual
dispatch:

1. macOS runner (`macos-latest`) with the **latest stable Xcode**.
2. JDK 17 via `actions/setup-java`.
3. `./gradlew :shared:linkReleaseFrameworkIosArm64` — builds the KMP framework.
4. `brew install xcodegen` + `xcodegen generate` — generates the Xcode project.
5. `xcodebuild archive` with `CODE_SIGNING_ALLOWED=NO` — unsigned release archive.
6. Packages `Payload/CloudStream.app` into a versioned IPA.
7. Uploads the IPA as an artifact and **publishes it to GitHub Releases**
   (a `v<version>-build.<run_number>` release plus a rolling `latest` release).

Build failures appear in the *Actions* tab; every successful run replaces the
`latest` release with the newest IPA.

## Troubleshooting

- **`import Shared` errors in Xcode** — build the framework first (step 1) so
  `Shared.framework` exists before generating the project.
- **Kotlin framework link task skipped** — Apple-target binaries can only be
  linked on macOS. Run Gradle on a Mac or in CI.
- **ATS / http streams fail** — `Info.plist` already sets
  `NSAllowsArbitraryLoads`; keep it enabled.
- **Gradle daemon memory** — `gradle.properties` sets `-Xmx4G`.
