// CloudStream for iOS - Kotlin Multiplatform settings file.
// This project ports the CloudStream Android app (recloudstream/cloudstream)
// to iOS. The Android `library` module has been removed intentionally:
// the provider API and models are re-implemented here as a pure
// Kotlin Multiplatform core shared by the iOS app.
pluginManagement {
    repositories {
        gradlePluginPortal()
        google()
        mavenCentral()
    }
}

dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}

rootProject.name = "CloudStream"

include(":shared")
