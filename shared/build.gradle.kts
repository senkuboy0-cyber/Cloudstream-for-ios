import org.jetbrains.kotlin.gradle.plugin.mpp.KotlinNativeTarget

plugins {
    kotlin("multiplatform")
    kotlin("plugin.serialization")
}

kotlin {
    // iOS targets. The IPA build uses iosArm64 (physical devices).
    iosArm64()
    iosSimulatorArm64()
    iosX64()

    sourceSets {
        commonMain.dependencies {
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
            implementation("org.jetbrains.kotlinx:kotlinx-datetime:0.8.0")
            // HTTP client: Darwin (NSURLSession) engine is used on iOS.
            implementation("io.ktor:ktor-client-core:3.5.0")
            implementation("io.ktor:ktor-client-darwin:3.5.0")
            implementation("io.ktor:ktor-client-content-negotiation:3.5.0")
            implementation("io.ktor:ktor-serialization-kotlinx-json:3.5.0")
            // HTML parsing (jsoup-compatible API, Kotlin Multiplatform)
            implementation("com.fleeksoft.ksoup:ksoup:0.2.6")
        }

        commonTest.dependencies {
            implementation(kotlin("test"))
        }
    }

    targets.withType<KotlinNativeTarget>().configureEach {
        binaries.framework {
            baseName = "Shared"
            // Dynamic framework, embedded into the app bundle by Xcode.
            // (Static framework link tasks are disabled by the KGP.)
        }
    }
}
